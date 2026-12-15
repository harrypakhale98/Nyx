import SwiftUI
import UIKit
import WidgetKit

/// Tonight's Moon for a wall or a desk in visionOS: its phase, how much of it is lit, and when the
/// next new moon comes (the dark nights stargazers plan around). Computed on device from the
/// date alone; no park, no network, no shared data. Also compiled into the app, for its DEBUG
/// renders of the widget's faces.
nonisolated struct MoonFacts: Sendable, Equatable {
    let date: Date
    let phaseName: String
    /// The lit fraction, from the true phase angle.
    let illumination: Double
    let waxing: Bool
    let phaseAngle: Double
    /// Where in the cycle the Moon is (0 new, 0.5 full).
    let fraction: Double
    let nextNewMoon: Date

    init(at date: Date, calendar: Calendar = .current) {
        // Tonight's Moon: its look at 10 PM on the evening `date` falls in, as the week below draws each
        // night and as every device names a night's Moon (`AstronomyEngine.moonPhase(night:park:)`), so the
        // headline gives tonight the window's figure whenever the widget refreshes.
        let glance = MoonWeek.Glance(at: MoonWeek.evening(at: date, calendar: calendar))
        self.date = date
        phaseName = glance.phaseName
        waxing = glance.waxing
        phaseAngle = glance.phaseAngle
        fraction = glance.fraction
        illumination = glance.illumination
        nextNewMoon = MoonWeek.newMoon(after: date)
    }
    /// The phase as every device names it, picks its symbol (`MoonPhase.symbolName`) and says it.
    var phase: MoonPhase { MoonPhase(fraction: fraction) }
    var percent: Int { phase.percentLit }
    /// "Waxing crescent, 23 percent lit. Next new moon Tuesday, October 21."
    var spoken: String {
        Sentences.join([Sentences.end(phase.spoken), String(localized: "Next new moon \(nextNewMoon.formatted(.dateTime.weekday(.wide).month(.wide).day())).")])
    }
}

/// The widget's faces. `simplified` is the far-away look (visionOS `levelOfDetail`): the Moon and
/// its percentage, large (and on the large face, the next new moon). The large face adds the
/// next seven nights' Moons (`MoonWeek`), the new moon's night ringed in amber.
struct MoonWidgetFace: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let facts: MoonFacts
    let family: WidgetFamily
    var simplified = false
    private static let ink = NyxPalette.starlight
    private static let amber = NyxPalette.amber
    /// Secondary lines by the iPhone's rule (`NyxPalette.mutedOpacity`), lifted under Increase Contrast.
    private var high: Bool { contrast == .increased }
    private var eyebrowInk: Color { Self.ink.opacity(NyxPalette.mutedOpacity(nightVision: false, highContrast: high)) }
    private var quiet: Color { eyebrowInk }
    var body: some View {
        // The large face's week, from the entry's date alone.
        let week = family == .systemLarge && !simplified ? MoonWeek(at: facts.date) : nil
        Group {
            if simplified {
                VStack(spacing: 10) {
                    WidgetMoon(facts: facts).frame(maxWidth: family == .systemLarge ? 200 : 120, maxHeight: family == .systemLarge ? 200 : 120)
                    Text(Percent.text(facts.percent)).font(.system(size: 44, weight: .light, design: .serif)).monospacedDigit().foregroundStyle(Self.amber)
                    if family == .systemLarge {
                        Text("New moon \(facts.nextNewMoon.formatted(.dateTime.month(.abbreviated).day()))").font(.system(.title3, design: .serif)).foregroundStyle(Self.ink)
                    }
                }
            } else if let week {
                large(week)
            } else if family == .systemSmall {
                // The least needed line goes first where the phase wraps or text is larger (the spoken label
                // says it all): the next new moon, then a smaller Moon.
                ViewThatFits(in: .vertical) {
                    small(moon: 64, newMoon: true)
                    small(moon: 64, newMoon: false)
                    small(moon: 44, newMoon: false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                HStack(spacing: 20) {
                    WidgetMoon(facts: facts).frame(width: 112, height: 112)
                    // Seven lines where they fit; above the default text size, or with German's three-line
                    // sentence, the closing sentence goes, then the eyebrow, never the top or bottom cut off.
                    ViewThatFits(in: .vertical) {
                        medium(eyebrow: true, sentence: true)
                        medium(eyebrow: true, sentence: false)
                        medium(eyebrow: false, sentence: false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
        // How much is lit in the quiet ink, as on the iPhone's Moon widget and the watch's Moon face; the
        // across-the-room figure stays the face's one amber number. Text sizes capped as the iPhone's widgets.
        .dynamicTypeSize(.small ... .xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Sentences.join([facts.spoken, week.map(Self.spokenWeek) ?? ""])))
    }
    private func small(moon side: CGFloat, newMoon: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetMoon(facts: facts).frame(width: side, height: side)
            Text(facts.phaseName).font(.system(.headline, design: .serif)).foregroundStyle(Self.ink).lineLimit(2).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
            Text(facts.phase.litText).font(.subheadline).monospacedDigit().foregroundStyle(quiet)
            if newMoon { Text("New moon \(facts.nextNewMoon.formatted(.dateTime.month(.abbreviated).day()))").font(.caption).foregroundStyle(quiet) }
        }
    }
    private func medium(eyebrow: Bool, sentence: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if eyebrow {
                Text("The Moon").textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.semibold)).kerning(Lettering.spaced ? 1.4 : 0).foregroundStyle(eyebrowInk)
            }
            Text(facts.phaseName).font(.system(.title2, design: .serif)).foregroundStyle(Self.ink).lineLimit(2).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
            Text(facts.phase.litText).font(.headline).monospacedDigit().foregroundStyle(quiet)
            Spacer(minLength: 6)
            Text("Next new moon").font(.caption).foregroundStyle(quiet)
            Text(facts.nextNewMoon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.system(.headline, design: .serif)).foregroundStyle(Self.ink)
            if sentence {
                Text("The darkest nights of the month come in the week around it.").font(.caption2).foregroundStyle(quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    /// Tonight's Moon (at 10 PM) above the week: each night's weekday, its Moon and how much is lit.
    private func large(_ week: MoonWeek) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                WidgetMoon(facts: facts).frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: 4) {
                    Text("The Moon").textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.semibold)).kerning(Lettering.spaced ? 1.4 : 0).foregroundStyle(eyebrowInk)
                    Text(facts.phaseName).font(.system(.title2, design: .serif)).foregroundStyle(Self.ink).lineLimit(2).minimumScaleFactor(0.85)
                    Text(facts.phase.litText).font(.headline).monospacedDigit().foregroundStyle(quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("The next seven nights").textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.semibold)).kerning(Lettering.spaced ? 1.4 : 0).foregroundStyle(eyebrowInk)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(week.nights.enumerated()), id: \.element.id) { index, night in
                    let newMoon = index == week.newMoonNight
                    VStack(spacing: 5) {
                        Text(night.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption2.weight(.semibold))
                            .foregroundStyle(newMoon ? Self.amber : quiet)
                        WidgetMoon(glance: night, side: 64).frame(width: 30, height: 30)
                            .padding(3)
                            .overlay { if newMoon { Circle().stroke(Self.amber, lineWidth: 1.5) } }
                        Text(Percent.text(night.percent)).font(.caption2).monospacedDigit().foregroundStyle(quiet)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            // Seven columns hold their shape; the face's spoken label carries every night at any size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text("Next new moon").font(.caption).foregroundStyle(quiet)
                Text(facts.nextNewMoon.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.system(.headline, design: .serif)).foregroundStyle(Self.ink)
                Text("The darkest nights of the month come in the week around it.").font(.caption2).foregroundStyle(quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    /// "The next seven nights: Saturday, 48 percent lit; Sunday, 59 percent lit; …"
    static func spokenWeek(_ week: MoonWeek) -> String {
        let nights = week.nights.map { String(localized: "\($0.date.formatted(.dateTime.weekday(.wide))), \($0.percent) percent lit") }
        // "; " as each language writes it: Japanese parts the nights with "。".
        let list = nights.dropFirst().reduce(nights.first ?? "", Phrase.addition)
        return String(localized: "The next seven nights: \(list).")
    }
    /// Deep indigo to void black, Nyx's night.
    static var background: LinearGradient {
        LinearGradient(colors: [NyxPalette.indigo, .black], startPoint: .top, endPoint: .bottom)
    }
}

/// The Moon from NASA's map, lit at tonight's phase, drawn once by the Moon shader into an image
/// (a widget cannot run a shader as it draws). Textbook orientation: north up, lit on the right
/// while waxing, as seen from the northern states: the widget follows no place, so it has no park's
/// tilt to turn by. A phase symbol stands in if the render fails, the one every device uses.
struct WidgetMoon: View {
    let phaseAngle: Double
    let waxing: Bool
    let phase: MoonPhase
    /// The rendered image's side in points (drawn at 2×): 240 for the face's Moon, less for the week's small ones.
    var side = 240.0
    init(facts: MoonFacts) { phaseAngle = facts.phaseAngle; waxing = facts.waxing; phase = facts.phase }
    init(glance: MoonWeek.Glance, side: Double) { phaseAngle = glance.phaseAngle; waxing = glance.waxing; phase = glance.phase; self.side = side }
    var body: some View {
        Group {
            if let image = Self.render(phaseAngle: phaseAngle, waxing: waxing, side: side) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: phase.symbolName(southern: false)).resizable().scaledToFit().foregroundStyle(.white)
            }
        }
        .accessibilityIgnoresInvertColors()
    }
    static func render(phaseAngle: Double, waxing: Bool, side: Double = 240) -> UIImage? {
        guard let map = UIImage(named: "MoonMap") else { return nil }
        let i = phaseAngle, a = waxing ? -Double.pi/2 : Double.pi/2
        let earthshine = 0.09*(1-cos(i))/2
        let shader = ShaderLibrary.nyxMoon(.float2(CGSize(width: side, height: side)), .float4(sin(i) * -sin(a), sin(i)*cos(a), cos(i), earthshine),
                                           .float4(1, 0, 0, 0), .image(Image(uiImage: map)))
        let renderer = ImageRenderer(content: Rectangle().fill(.black).frame(width: side, height: side).colorEffect(shader))
        renderer.scale = 2
        return renderer.uiImage
    }
}

#Preview("Widget faces") {
    let facts = MoonFacts(at: .now)
    VStack(spacing: 30) {
        MoonWidgetFace(facts: facts, family: .systemSmall).padding(16).frame(width: 170, height: 170).background(MoonWidgetFace.background, in: .rect(cornerRadius: 24))
        MoonWidgetFace(facts: facts, family: .systemMedium).padding(16).frame(width: 360, height: 170).background(MoonWidgetFace.background, in: .rect(cornerRadius: 24))
        MoonWidgetFace(facts: facts, family: .systemSmall, simplified: true).padding(16).frame(width: 170, height: 170).background(MoonWidgetFace.background, in: .rect(cornerRadius: 24))
    }
    .padding(40)
}

#Preview("Large face: tonight and the week") {
    MoonWidgetFace(facts: MoonFacts(at: .now), family: .systemLarge).padding(16).frame(width: 364, height: 382)
        .background(MoonWidgetFace.background, in: .rect(cornerRadius: 24)).padding(40)
}

#Preview("Large face: the new moon's week, and far away") {
    // A week holding a new moon (ringed in amber), and the simplified look from across the room.
    let date = MoonWeek.newMoon(after: .now).addingTimeInterval(-3*86400)
    HStack(spacing: 30) {
        MoonWidgetFace(facts: MoonFacts(at: date), family: .systemLarge).padding(16).frame(width: 364, height: 382)
            .background(MoonWidgetFace.background, in: .rect(cornerRadius: 24))
        MoonWidgetFace(facts: MoonFacts(at: date), family: .systemLarge, simplified: true).padding(16).frame(width: 364, height: 382)
            .background(MoonWidgetFace.background, in: .rect(cornerRadius: 24))
    }
    .padding(40)
}

#Preview("Large face, accessibility size") {
    MoonWidgetFace(facts: MoonFacts(at: .now), family: .systemLarge).padding(16).frame(width: 364, height: 382)
        .background(MoonWidgetFace.background, in: .rect(cornerRadius: 24)).dynamicTypeSize(.accessibility2).padding(40)
}

#Preview("Widget faces, accessibility size") {
    MoonWidgetFace(facts: MoonFacts(at: .now), family: .systemMedium).padding(16).frame(width: 360, height: 260)
        .background(MoonWidgetFace.background, in: .rect(cornerRadius: 24)).dynamicTypeSize(.accessibility2)
}
