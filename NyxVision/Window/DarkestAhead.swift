import SwiftUI

/// The darkest of the chosen park's next nights (`NightPlanner.horizon`, as on the iPhone), best first (`NightsAhead`), scored as the
/// night above is. A tap opens that night in the planner, as the ornament's arrows would, and the
/// night on show is marked. Nights without a full cloud forecast say so in the iPhone's words:
/// "Early look" or "Estimate" under the score, and the first of them explained beneath. A park
/// closure is marked on every night ("Closure alert", its words above and in VoiceOver), as is a park
/// that closes every night, and a night smoke holds down says so, as the iPhone's rows do.
struct DarkestAhead: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let park: Park
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VisionEyebrow(text: "Darkest of the next \(NightPlanner.horizon) nights")
            if let ahead = model.ahead, ahead.park.id == park.id {
                // Side by side; stacked at accessibility sizes, where three columns would clip.
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                // One height for the row (see `NightDetail`'s fact cells).
                layout { ForEach(ahead.picks) { pick in row(pick) } }.fixedSize(horizontal: false, vertical: true)
                footnote(ahead)
            } else {
                ProgressView()
                    .accessibilityLabel(Text("Darkest of the next \(NightPlanner.horizon) nights")).accessibilityValue(Text("Computing"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func row(_ pick: NightsAhead.Pick) -> some View {
        let night = pick.night, chosen = pick.offset == model.nightOffset, inputs = model.inputs
        return Button { withAnimation(NyxMotion.spring(reduced: reduceMotion)) { model.nightOffset = pick.offset } } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(name(pick)).font(.system(.headline, design: .serif)).foregroundStyle(palette.ink)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(night.score.value, format: .number).scoreNumeral(.largeTitle, accent: palette.accent)
                    Text(night.compactBandLabel).font(.callout).foregroundStyle(palette.muted)
                }
                HStack(spacing: 8) {
                    // The phase as Nyx draws it, its other side lit in the southern sky (American Samoa), as on every device.
                    MoonGlyph(phase: night.sky.moon, southern: night.park.latitude < 0).foregroundStyle(palette.ink)
                    Text(night.sky.moon.litText).font(.subheadline).foregroundStyle(palette.muted)
                }
                // Its mark and ink, as the smoke line beside the score above.
                if let smoke = night.smokeLabel {
                    Label(smoke, systemImage: "smoke").font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
                }
                // The closure's own words stand above the score; each night carries the mark, after the
                // park's nightly closing where it has one (`AccessLine`'s order).
                ForEach(AccessLine.lines(park, closure: inputs.closure(park)), id: \.self) { line in
                    VisionCaution(line: line, short: line == .closesAtNight ? nil : Text("Closure alert")).font(.subheadline)
                }
            }
            // One height for the row, as the night's fact cells.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(18)
            .background(palette.cardFill, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(chosen ? palette.ink : palette.line, lineWidth: chosen ? 2 : palette.hairline))
            .contentShape(.hoverEffect, .rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name(pick)))
        .accessibilityValue(Text(verbatim: spoken(night, inputs: inputs)))
        .accessibilityHint(Text("Shows this night in the planner"))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
    /// What the card draws, in its order: the score, how much of the Moon is lit, smoke that holds the score
    /// down, then the closing and the closure. That smoke is not counted is added only where the night above,
    /// which draws why for itself, counts it.
    private func spoken(_ night: Night, inputs: ScoreInputs) -> String {
        let above = model.plan.flatMap { $0.park.id == park.id ? inputs.smokeNote(park, night: $0.night) : nil }
        let drawn = [night.scoreWithBasis, night.sky.moon.litText, night.smokeLabel].compactMap { $0.map { Sentences.end($0) } }
        return Sentences.join(drawn+inputs.spokenAccess(park, night: night, smokeDrawn: above != nil))
    }
    private func name(_ pick: NightsAhead.Pick) -> String {
        pick.offset == 0 ? String(localized: "Tonight") : park.dayLabel(pick.night.id)
    }
    /// Why the nights rank low (no true darkness in reach), in Siri's words on every device
    /// (`Park.noDarknessAhead`), or what the first night without a full forecast rests on, in the
    /// words under the score above.
    @ViewBuilder private func footnote(_ ahead: NightsAhead) -> some View {
        if ahead.noDarkness {
            Text(verbatim: park.noDarknessAhead(NightPlanner.horizon))
                .font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
        } else if let estimate = ahead.firstEstimate {
            VStack(alignment: .leading, spacing: 2) {
                Text(name(estimate)).font(.footnote.weight(.semibold))
                Text(model.cloudCaption(estimate.night)).font(.footnote)
            }
            .foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The preview's frame: the night panel's width, on the window's glass.
private struct AheadPreview: View {
    let model: VisionModel
    var palette = VisionPalette()
    var body: some View {
        Group { if let park = model.park { DarkestAhead(park: park) } }
            .padding(40).frame(width: 820)
            .environment(model).environment(\.visionPalette, palette)
            .glassBackgroundEffect()
    }
}

#Preview("Darkest ahead, usual clouds (cached forecast absent)") {
    AheadPreview(model: VisionModel(now: .now))
}

#Preview("Darkest ahead, no true darkness: Denali in June") {
    let model = VisionModel(now: (try? Date("2026-06-21T21:00:00Z", strategy: .iso8601)) ?? .now)
    model.selectedID = "dena"
    return AheadPreview(model: model)
}

#Preview("Darkest ahead, a park that closes at night: White Sands") {
    let model = VisionModel(now: .now)
    model.selectedID = "whsa"
    return AheadPreview(model: model)
}

#Preview("Darkest ahead, night vision and Reduce Transparency") {
    let model = VisionModel(now: .now)
    model.nightVision = true
    return AheadPreview(model: model, palette: VisionPalette(nightVision: true, solid: true))
}

#Preview("Darkest ahead, accessibility size") {
    AheadPreview(model: VisionModel(now: .now)).dynamicTypeSize(.accessibility3)
}

#Preview("Darkest ahead, largest accessibility size") {
    AheadPreview(model: VisionModel(now: .now)).dynamicTypeSize(.accessibility5)
}

#if DEBUG
#Preview("Darkest ahead, forecast and early looks, a later night chosen") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 30, issued: .now)
    model.nightOffset = 3
    return AheadPreview(model: model)
}
#endif
