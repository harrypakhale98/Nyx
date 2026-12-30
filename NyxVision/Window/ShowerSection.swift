import SwiftUI

/// "Next meteor shower", first in the park list: the shower and its peak, then the one place and night to watch it
/// from, with that night's score, as `ShowerPlanner` answers on every device. Choosing it opens that park on that
/// night with the clock at the best moment. From tonight on, whatever night the list below is on.
///
/// With a shower close but no park to send anyone to (`.nowhere`: a bright Moon, say), it says so, since a shower in
/// the news is worth being told not to drive for; under that, the first later shower with somewhere to go, a
/// row that opens its night. With none close (`.quiet`) it is not there: for weeks on end it would push the darkest park down the list to say that nothing is happening, and Siri still answers when the next one is.
struct ShowerSection: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    var body: some View {
        if let plan = model.shower {
            if plan.state != .quiet { section(plan) }
        } else if model.showerIsClose {
            // The section's place, kept while it is worked out, so the parks do not move down under someone reading.
            section(nil)
        }
    }
    private func section(_ plan: ShowerPlan?) -> some View {
        Section {
            Group {
                if let plan, let row = plan.rows.first {
                    ShowerRow(plan: plan, row: row)
                } else if let message = plan?.message() {
                    Text(message).font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(verbatim: plan?.message(spoken: true) ?? message))
                        .listRowHoverEffectDisabled()
                    if let later = model.laterShower, let row = later.recommended {
                        VisionEyebrow(Text("The next one to go out for", comment: "Small heading in the list of meteor showers, when no place in reach shows the coming shower well. Under it stands the next shower that has a place and night to go to. 'One' is a meteor shower."))
                            .listRowHoverEffectDisabled()
                        ShowerRow(plan: later, row: row, isNext: false)
                    }
                } else {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(Text(verbatim: ShowerPlan.title)).accessibilityValue(Text("Computing"))
                        .listRowHoverEffectDisabled()
                }
            }
            .padding(.leading, ParkList.inset)
        } header: {
            VisionEyebrow(verbatim: ShowerPlan.title).padding(.leading, ParkList.inset)
        }
    }
}

/// The shower's one row, set as a park's row is: the headline over it, since the score is the park's night and not the
/// shower's; then the park beside its score, the night where it is not the peak's own (the headline dates the peak),
/// and the rate in plain words, never in the score's numeral or its amber. Why this night, where another there scores higher
/// (the list below names that one's score). What stands about getting in follows, a
/// danger alert too, as this is one answer and not a ranking, then how to get there where a car does not simply drive in. Stacked at accessibility sizes, as a park's row.
struct ShowerRow: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: ShowerPlan
    let row: ShowerPlan.Row
    /// False for a later shower's row, which "Next meteor shower" must not name to Voice Control.
    var isNext = true
    var body: some View {
        Button { model.openShower(row, reduceMotion: reduceMotion) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(plan.headline).font(.subheadline.weight(.medium)).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        place
                        HStack(alignment: .firstTextBaseline, spacing: 10) { numeral; band }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        place
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 0) { numeral; band }
                    }
                }
                if let why = row.whyThisNight { Text(verbatim: why).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true) }
                let lines = row.access(inList: false, unchecked: unchecked)
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 4) { ForEach(lines, id: \.self) { VisionCaution(line: $0).font(.caption) } }
                }
                // Drawn as well as spoken (`ShowerPlan.Row.spoken`), as on the iPhone's shower page.
                GettingThere(park: row.park, font: .caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Sentences.join([Sentences.end(plan.headline), row.spoken(inList: false, unchecked: unchecked)])))
        .accessibilityHint(row.best == nil ? Text("Shows this night in the planner")
            : Text("Opens this park on this night, with the clock at the best moment", comment: "VoiceOver, on the next meteor shower's row in the park list on Vision Pro. The clock is the one that moves the sky through the night."))
        .accessibilityAddTraits(.isButton)
        .accessibilityInputLabels((isNext ? [Text(verbatim: ShowerPlan.title)] : [])+[Text(verbatim: plan.shower.localizedName)])
    }
    private var unchecked: String? { model.inputs.uncheckedNote(row.park, closure: row.closure) }
    private var place: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.park.shortName).font(.system(.body, design: .serif)).foregroundStyle(palette.ink)
            if !row.shower.isPeakNight {
                Text(row.isTonight ? String(localized: "Tonight") : row.park.dayLabel(row.night.id)).font(.caption).foregroundStyle(palette.muted)
            }
            Text(row.rate).font(.caption).foregroundStyle(palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
    private var numeral: some View { Text(row.night.score.value, format: .number).scoreNumeral(.title2, accent: palette.accent) }
    private var band: some View { Text(row.night.compactBandLabel).font(.caption2).foregroundStyle(palette.muted) }
}

#if DEBUG
/// The list on a pinned night, with the parks given (all 63 without).
private struct ShowerPreview: View {
    let model: VisionModel
    let palette: VisionPalette
    init(_ day: String, parks ids: [String]? = nil, cover: Double? = nil, alert: String? = nil, red: Bool = false) {
        let now = (try? Date(day+"T21:00:00Z", strategy: .iso8601)) ?? .now
        let all = (try? ParkData.load()) ?? []
        model = VisionModel(now: now, parks: ids.map { ids in all.filter { ids.contains($0.id) } })
        if let cover { model.forecasts = VisionModel.fixture(parks: model.parks, cover: cover, issued: now) }
        if let alert { model.alerts = VisionModel.alertFixture(alert, parks: model.parks, updated: now) }
        palette = VisionPalette(nightVision: red)
    }
    var body: some View {
        ParkList(query: "").environment(model).environment(\.visionPalette, palette)
            .modifier(NightVisionFilter(enabled: palette.nightVision, red: palette.base.red))
            .background { if palette.nightVision { palette.nightPanel } }
            .frame(width: 360, height: 700)
    }
}

#Preview("Shower: tonight, with a forecast") { ShowerPreview("2026-12-13", cover: 10) }
#Preview("Shower: past the forecast") { ShowerPreview("2026-11-25", cover: 10) }
#Preview("Shower: night vision") { ShowerPreview("2026-12-13", cover: 10, red: true) }
#Preview("Shower: rates that vary (Quadrantids)") { ShowerPreview("2027-01-02", cover: 10) }
#Preview("Shower: a closure at the only park") { ShowerPreview("2026-12-13", parks: ["jotr"], alert: "closure") }
#Preview("Shower: a danger alert") { ShowerPreview("2026-12-13", parks: ["jotr"], alert: "danger") }
#Preview("Shower: a park that closes at night") { ShowerPreview("2026-12-13", parks: ["whsa"]) }
#Preview("Shower: a park reached by boat or plane") { ShowerPreview("2026-12-13", parks: ["drto"], cover: 10) }
#Preview("Shower: nowhere, a bright Moon (April Lyrids)") { ShowerPreview("2027-04-18") }
#Preview("Shower: none close, no section") { ShowerPreview("2027-02-20") }
#Preview("Shower: largest accessibility size") { ShowerPreview("2026-12-13", cover: 10).dynamicTypeSize(.accessibility5) }
#Preview("Shower: largest accessibility size, closure and nightly closing") { ShowerPreview("2026-12-13", parks: ["whsa"], alert: "closure").dynamicTypeSize(.accessibility5) }
#endif
