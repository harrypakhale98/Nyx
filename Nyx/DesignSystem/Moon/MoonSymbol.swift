import SwiftUI

/// The lit part of the Moon's disc: the bright limb (a semicircle) closed by the terminator, a half-ellipse
/// whose horizontal semi-axis is cos(phase angle)·r. The one outline every drawn Moon fills (`MoonDisc`, `MoonPhaseDisc`).
nonisolated struct MoonLitShape: Shape {
    var illumination: Double
    var litRight: Bool
    var samples = 48
    func path(in rect: CGRect) -> Path {
        Self.path(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height)/2, illumination: illumination, litRight: litRight, samples: samples)
    }
    static func path(center: CGPoint, radius r: Double, illumination: Double, litRight: Bool, samples: Int) -> Path {
        let k = 1-2*min(1, max(0, illumination)), side: Double = litRight ? 1 : -1
        var path = Path()
        // Bright limb from the north pole to the south pole, then back up the terminator.
        for i in 0...samples {
            let t = -Double.pi/2+Double.pi*Double(i)/Double(samples)
            let point = CGPoint(x: center.x+side*r*cos(t), y: center.y+r*sin(t))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        for i in stride(from: samples, through: 0, by: -1) {
            let t = -Double.pi/2+Double.pi*Double(i)/Double(samples)
            path.addLine(to: CGPoint(x: center.x+side*k*r*cos(t), y: center.y+r*sin(t)))
        }
        path.closeSubpath()
        return path
    }
}

/// The phase as Nyx draws it small, in one ink: the lit part solid, the rest of the disc faint, a fine rim
/// all round so a new Moon is still a Moon, about half as strong so a thin crescent stands out from it
/// (with the disc beneath, 3.1:1 in the dimmest night-vision red, 7:1 in starlight). It is told by opacity alone, which every widget rendering mode
/// keeps (full colour, accented, vibrant), so the bright part is the lit part wherever it is shown. The
/// system's phase symbols are two pictures that trade light for dark with the appearance, on some
/// platforms the wrong way round for a dark sky. Fills its frame; south of the equator the Moon stands
/// upside down, so its other side is lit. `MoonGlyph` is the same sized as text.
struct MoonPhaseDisc: View {
    let phase: MoonPhase
    let southern: Bool
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().opacity(0.25)
                MoonLitShape(illumination: phase.illumination, litRight: phase.waxing != southern)
                Circle().strokeBorder(lineWidth: max(0.5, side*0.045)).opacity(0.5)
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width/2, y: proxy.size.height/2)
        }
        // Smart Invert would light the dark side.
        .accessibilityIgnoresInvertColors()
    }
}

/// The drawn phase at the size of the text around it, standing on its baseline as a symbol does: for
/// Lock Screen widgets, complications and rows, where the Moon's own picture would be too small.
/// In the inline faces, which take only text and a symbol, `MoonPhase.symbolName(southern:)` is used instead.
struct MoonGlyph: View {
    let phase: MoonPhase
    let southern: Bool
    var body: some View {
        Image(systemName: "moonphase.full.moon").hidden().overlay { MoonPhaseDisc(phase: phase, southern: southern) }
    }
}

/// A night's Moon as a glyph, named for VoiceOver. Shared by the iPhone widgets and the watch.
struct MoonSymbol: View {
    let night: Night
    var body: some View {
        MoonGlyph(phase: night.sky.moon, southern: night.park.latitude < 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(night.sky.moon.spoken)
    }
}

extension MoonPhase {
    /// The phase as VoiceOver says it on every surface, the name first: "Waxing crescent, 23 percent lit".
    nonisolated var spoken: String { String(localized: "\(name), \(percentLit) percent lit") }
    /// The SF Symbol for this phase as seen from a place: south of the equator the Moon stands
    /// upside down, so its lit side is the other one (a waxing crescent lit on the left). Chosen by
    /// name rather than by turning the image, so it holds inside text (an inline widget's
    /// "☾ 94 Joshua Tree"), where a symbol cannot be turned.
    /// Only for the inline faces: iOS draws the plain name lit side bright over the dark of a Lock Screen, and the
    /// watch draws it the other way round in every appearance, so there it is the `.inverse` one
    /// (both measured from the pixels, `MoonGlyphTests`). Anywhere a view can stand, use `MoonGlyph`.
    nonisolated func symbolName(southern: Bool) -> String {
        var name = symbolName
        let mirror = ["waxing": "waning", "waning": "waxing", "first.quarter": "last.quarter", "last.quarter": "first.quarter"]
        if southern, let turn = mirror.first(where: { name.contains($0.key) }) { name = name.replacingOccurrences(of: turn.key, with: turn.value) }
        #if os(watchOS)
        return name+".inverse"
        #else
        return name
        #endif
    }
    /// The SF Symbol for this phase from the northern sky, on the same boundaries as `name`.
    nonisolated var symbolName: String {
        switch fraction {
        case ..<0.03, 0.97...: "moonphase.new.moon"
        case ..<0.22: "moonphase.waxing.crescent"
        case ..<0.28: "moonphase.first.quarter"
        case ..<0.47: "moonphase.waxing.gibbous"
        case ..<0.53: "moonphase.full.moon"
        case ..<0.72: "moonphase.waning.gibbous"
        case ..<0.78: "moonphase.last.quarter"
        default: "moonphase.waning.crescent"
        }
    }
}

// Not on visionOS: the Vision Pro widget compiles this file without the night planner.
#if !os(visionOS)
#Preview("The Moon symbol • four weeks of nights") {
    // From the engine alone: this file is shared with the widgets, the watch and Vision Pro.
    if let park = try? ParkData.load().first(where: { $0.id == "jotr" }) {
        let tonight = park.currentNight(at: .now)
        let nights = (0..<28).map { NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.date(tonight, addingDays: $0)), forecast: nil, detail: nil, now: .now) }
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(36)), count: 7)) {
            ForEach(nights) { night in MoonSymbol(night: night).font(.title2) }
        }.padding().background(.black).foregroundStyle(NyxPalette.starlight)
    }
}
#endif
