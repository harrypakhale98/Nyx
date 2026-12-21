import SwiftUI

/// The ornament under the window: step between nights, and scrub one night from sunset to
/// sunrise. The immersive sky turns with it; the Moon and planets move against the stars.
struct NightControls: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// While the slider is held in the immersive sky: where the hand has put it. The sky follows
    /// no faster than `VisionModel.comfortableTurn` (or, under Reduce Motion, once on letting go),
    /// so the thumb shows the hand and the time above it shows the sky.
    @State private var held: Double?
    @State private var editing = false
    /// The height of the system's small slider track, for its outline (measured on visionOS 26).
    private static let track: CGFloat = 16
    /// The slider's fill and outline: 3:1 or more on the ornament, under the score's full strength.
    private var strength: Color { palette.ink.opacity(palette.nightVision ? 0.8 : 0.6) }
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 26))
        layout {
            nightStepper
            if let plan = model.plan { clock(plan) }
        }
        .padding(.horizontal, 28).padding(.vertical, 18)
        .frame(minWidth: 760)
        // The window's night over the glass, or the small times at the slider's ends wash out over a
        // bright room. Under Reduce Transparency a solid panel, as the Moon's controls have (`MoonControls`).
        .background { if !model.nightVision, !palette.solid { Self.shape.fill(palette.nightWash) } }
        .glassBackgroundEffect(in: Self.shape, displayMode: model.nightVision || palette.solid ? .never : .always)
        .background {
            if model.nightVision { Self.shape.fill(palette.nightPanel) }
            else if palette.solid { Self.shape.fill(palette.solidPanel) }
        }
        .modifier(NightVisionFilter(enabled: model.nightVision, red: palette.base.red))
        // Turns red with the window (`NightVisionWindow`), on the same curve, not a frame apart.
        .animation(NyxMotion.spring(reduced: reduceMotion), value: model.nightVision)
    }
    /// A capsule while the controls sit in one row; a rounded panel where they stack.
    private static let shape = RoundedRectangle(cornerRadius: 56)
    /// Another night: what moves for it (the ring in "Darkest of the next 30 nights") does so on the shared spring.
    private func show(night offset: Int) {
        withAnimation(NyxMotion.spring(reduced: reduceMotion)) { model.nightOffset = offset }
    }

    private var nightStepper: some View {
        @Bindable var model = model
        return HStack(spacing: 10) {
            Button { show(night: model.nightOffset - 1) } label: { Image(systemName: "chevron.backward") }
                .quietAtNight(palette)
                .disabled(model.nightOffset == 0)
                .accessibilityLabel(Text("Previous night"))
            VStack(spacing: 0) {
                Text(nightTitle).font(.system(.headline, design: .serif))
                if model.nightOffset > 0 {
                    // Regular control size: a full 44 pt target, set small by its type.
                    Button("Back to tonight") { show(night: 0) }
                        .quietAtNight(palette)
                        .font(.callout).buttonStyle(.bordered).buttonBorderShape(.capsule).padding(.top, 6)
                }
            }
            .frame(minWidth: 130)
            Button { show(night: model.nightOffset + 1) } label: { Image(systemName: "chevron.forward") }
                .quietAtNight(palette)
                .disabled(model.nightOffset >= 365)
                .accessibilityLabel(Text("Next night"))
        }
        .buttonBorderShape(.circle)
        // The night's name is there at once: fading, the old one could stand beside the new night's Moon.
        .animation(nil, value: model.nightOffset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Night"))
    }
    private var nightTitle: String {
        guard let park = model.park else { return "" }
        return model.nightOffset == 0 ? String(localized: "Tonight") : park.dayLabel(model.night(for: park))
    }

    /// Sunset's time, the slider and sunrise's in a row, then the button. At accessibility sizes the
    /// row would overrun the ornament, so it stacks: the slider over its two ends, the button below.
    @ViewBuilder private func clock(_ plan: NightPlan) -> some View {
        let park = plan.park, span = plan.span
        let now = SkyDome.moment(model.fraction, in: span)
        if typeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                scrubber(park, now: now)
                HStack {
                    edge(park.time(span.start))
                    Spacer(minLength: 12)
                    edge(park.time(span.end))
                }
                middle(plan)
            }
        } else {
            HStack(spacing: 14) {
                edge(park.time(span.start))
                scrubber(park, now: now)
                edge(park.time(span.end))
                middle(plan)
            }
        }
    }
    /// The night's first or last time beside the slider; the slider's own value says the time.
    private func edge(_ time: String) -> some View {
        Text(time).font(.caption).foregroundStyle(palette.muted).monospacedDigit().accessibilityHidden(true)
    }
    private func scrubber(_ park: Park, now: Date) -> some View {
        VStack(spacing: 4) {
            Text(park.time(now)).font(.system(.title3, design: .serif)).monospacedDigit().foregroundStyle(palette.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText())
            Slider(value: Binding(get: { held ?? model.fraction }, set: { scrub(to: $0) }), in: 0...1) {
                Text("Time of night")
            } onEditingChanged: { began in
                editing = began
                guard !began, let target = held else { return }
                held = nil
                // Reduce Motion in the sky: one move, without a sweep, once the hand lets go.
                if reduceMotion, model.immersiveOpen { model.move(to: target, reduceMotion: true) }
            }
            // Starlight short of full strength and a step smaller, so the brightest thing in view stays the score.
            // Amber is the score's and light's. The empty part of the system's track is as dark as the panel, so
            // an outline shows how far the night still goes.
            .tint(strength)
            .controlSize(.small)
            .overlay { Capsule().strokeBorder(strength, lineWidth: 2.5).frame(height: Self.track).allowsHitTesting(false).accessibilityHidden(true) }
            .frame(minWidth: 280)
            .accessibilityValue(model.skyMoment.map { Text("\(park.time(now)), \($0.twilight)") } ?? Text(park.time(now)))
        }
    }
    /// With no true darkness (an Alaskan summer), the same button goes to the middle of the night.
    private func middle(_ plan: NightPlan) -> some View {
        let dark = plan.sky.darkHours > 0
        return Button { model.darkest(reduceMotion: reduceMotion) } label: {
            Label(dark ? "Middle of true darkness" : "Middle of the night", systemImage: "moon.stars")
        }
        .quietAtNight(palette)
        .help(dark ? Text("Middle of true darkness") : Text("Middle of the night, halfway from sunset to sunrise"))
        .accessibilityHint(dark ? Text("Moves the clock to the middle of true darkness") : Text("Moves the clock halfway from sunset to sunrise"))
    }
    /// The slider in the window moves the clock directly. In the immersive sky it is a drag of
    /// the whole sky, so it takes the sky's rules: the comfortable turn while held, and under
    /// Reduce Motion a single jump when let go (a VoiceOver adjustment, with no hold, jumps at once).
    private func scrub(to value: Double) {
        guard model.immersiveOpen else { model.cancelSweep(); model.fraction = value; return }
        if editing { held = value }
        if !reduceMotion { model.turn(toward: value) } else if !editing { model.move(to: value, reduceMotion: true) }
    }
}

#Preview("Night controls") {
    NightControls().environment(VisionModel(now: .now))
}

#Preview("Night controls, a later night, no true darkness") {
    // Denali in June: no true darkness, and a night after tonight (Back to tonight shown).
    let model = VisionModel(now: (try? Date("2026-06-21T21:00:00Z", strategy: .iso8601)) ?? .now)
    model.selectedID = "dena"
    model.nightOffset = 2
    return NightControls().environment(model)
}

#Preview("Night controls, Reduce Transparency") {
    NightControls().environment(VisionModel(now: .now)).environment(\.visionPalette, VisionPalette(solid: true))
}

#Preview("Night controls, night vision") {
    let model = VisionModel(now: .now)
    model.nightVision = true
    return NightControls().environment(model).environment(\.visionPalette, VisionPalette(nightVision: true))
}

#Preview("Night controls, accessibility size") {
    NightControls().environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility3)
}

#Preview("Night controls, largest accessibility size") {
    NightControls().environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility5)
}
