import SwiftUI
import WidgetKit

/// The Moon widget: tonight's Moon, how much is lit, whether it is up, and its next rise or set at
/// a park. Computed from the date alone (no forecast), so it is never stale. Shared by the widget
/// extension and the app's DEBUG review screen.
struct MoonEntry: TimelineEntry {
    let date: Date
    let moon: MoonNow
    /// The park whose rise and set times are shown; nil shows the phase alone.
    let park: Park?
    /// The park's night at `date`, for the app's picture of that night's Moon and its lit fraction.
    let night: Date?
    let nightVision: Bool
    /// Set to a place no longer saved (`TonightProvider.unsaved`): its name, or "" when the setting
    /// kept none. The widget says so rather than showing the Moon from nowhere in particular.
    let unsaved: String?
    /// `nights`: the park's nights already worked out for this timeline (`MoonNights`), so its entries share them.
    init(date: Date, park: Park?, nightVision: Bool, unsaved: String?=nil, nights: MoonNights?=nil) {
        self.date=date; self.park=park; self.nightVision=nightVision; self.unsaved=unsaved
        let night=park.map { $0.currentNight(at: date) }
        // Tonight's Moon: the night's lit fraction, as the Tonight widget shows it, so two widgets
        // never give tonight's Moon two figures; up or down and the next rise or set stay live.
        let events=park.flatMap { park in nights.map { MoonNow.events(at: park, around: date, sky: $0.sky) } }
        moon=MoonNow(at: date, park: park, events: events, night: night)
        self.night=night
    }
    /// When a timeline from `now` redraws, through `end`: now, every hour for a day, a second past each
    /// rise and set ("up now" and the next event), and the park's sunrise turnovers, where its night,
    /// and so the night's lit fraction, moves on as the Tonight widget's does (`Park.nightTurnovers`).
    static func moments(from now: Date, park: Park?, nights: MoonNights?=nil) -> (dates: [Date], end: Date) {
        let hour=Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        let end=hour.addingTimeInterval(23*3600)
        let events=park.map { MoonNow.events(at: $0, around: now, sky: nights?.sky).map(\.date).filter { $0>now && $0<end } } ?? []
        let turnovers=park?.nightTurnovers(from: now, to: end) ?? []
        return (Set([now]+(0..<24).map { hour.addingTimeInterval(Double($0)*3600) }+events.map { $0.addingTimeInterval(1) }+turnovers).sorted(), end)
    }
    /// The system's redacted placeholder: the Moon at Joshua Tree from the bundled parks, never the
    /// App Group's snapshot (0.8 MB, decoded synchronously, for a shape drawn redacted).
    static func placeholder(at date: Date = .now) -> MoonEntry {
        MoonEntry(date: date, park: (try? ParkData.load())?.first { $0.id == Park.defaultID }, nightVision: false)
    }
}
/// One park's nights for a whole Moon timeline: each of its 25 or so entries finds its rise and set
/// among the same three or four nights, worked out once here rather than three times an entry.
nonisolated final class MoonNights {
    let park: Park
    private let engine=AstronomyEngine()
    private var kept: [Date: SkyConditions]=[:]
    init(park: Park) { self.park=park }
    func sky(_ evening: Date) -> SkyConditions {
        if let night=kept[evening] { return night }
        let night=engine.conditions(for: park, on: evening)
        kept[evening]=night
        return night
    }
}
struct MoonWidgetView: View {
    @Environment(\.widgetFamily) private var systemFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var previewFamily: WidgetFamily?=nil
    private var family: WidgetFamily { previewFamily ?? systemFamily }
    let entry: MoonEntry
    /// Whether the stars fade under the words (`shadesSky`), as on the Tonight widget (`TonightWidgetView.shadesStars`).
    var shadesStars: Bool?=nil
    private var tinted: Bool { renderingMode != .fullColor }
    /// The app's night look: its red (brighter by choice or under Increase Contrast) and contrast.
    private var look: NightLook { NightLook(contrast: contrast, legibility: legibility, nightVision: entry.nightVision && !tinted) }
    private var nightVision: Bool { look.nightVision }
    private var ink: Color { tinted ? .white : look.ink }
    private var muted: Color { tinted ? ink.opacity(look.mutedOpacity) : look.muted }
    /// The Moon's words, shared with the watch's Moon complication (`MoonRectangleText`): park time,
    /// with the park's zone where its clock is not this iPhone's.
    private var text: MoonRectangleText { MoonRectangleText(moon: entry.moon, park: entry.park, device: .current) }
    /// How much is lit, in the reader's own percent style ("42 %" where that is the custom).
    private var percent: String { Percent.text(entry.moon.phase.percentLit) }
    private var southern: Bool { (entry.park?.latitude ?? 1)<0 }
    var body: some View {
        Group {
            if let name=entry.unsaved { UnsavedPlaceFace(name: name, family: family, muted: muted) }
            else { content.accessibilityElement(children: .ignore).accessibilityLabel(summary) }
        }
        .foregroundStyle(ink)
        .shadesSky((shadesStars ?? (previewFamily == nil)) && !tinted && !WidgetSky.accessory(family))
        .containerBackground(for: .widget) { WidgetSky(seed: "moon", ink: ink) }
        .widgetURL(URL(string: entry.park.map { "nyx://park/\($0.id)" } ?? "nyx://tonight"))
    }
    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            // An inline face takes text and an SF Symbol only: a drawn Moon is left out.
            Label { Text(verbatim: "\(entry.moon.phase.name) · \(percent)") } icon: { Image(systemName: entry.moon.phase.symbolName(southern: southern)) }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    symbol.font(.title3).widgetAccentable()
                    Text(verbatim: percent).font(.caption2.weight(.medium)).monospacedDigit().contentTransition(.counting(reduced:reduceMotion))
                }
            }.dynamicTypeSize(.small ... .xxxLarge)
        case .accessoryRectangular:
            // Three lines on the Lock Screen: the phase as the heading, how much is lit, then the
            // next rise or set in park time (the park's name dropped before the time is cut).
            let text=self.text
            VStack(alignment: .leading, spacing: 1) {
                // The Moon stays beside its name; a long name ("Abnehmender Mond") shrinks before it is cut.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    symbol.font(.footnote).widgetAccentable()
                    Text(text.phase).lineLimit(1).minimumScaleFactor(0.5)
                }.font(.system(.headline, design: .serif))
                Text(text.lit).font(.caption).lineLimit(1)
                if let event=text.event, let short=text.shortEvent {
                    ViewThatFits(in: .horizontal) {
                        Text(event).lineLimit(1)
                        Text(short).lineLimit(1).minimumScaleFactor(0.8)
                    }.font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(.small ... .xxxLarge)
        default:
            Group {
                if typeSize > .xLarge {
                    // The reader's larger text first, where every line stands whole: the eyebrow goes and the disc gives
                    // up size, then the park's name, then whether it is up; else the standard face at the largest size it holds.
                    ViewThatFits(in: .vertical) {
                        largeTextFace(text.litNow, text.event).ownType().dynamicTypeSize(.small ... .xxxLarge)
                        largeTextFace(text.litNow, text.shortEvent).ownType().dynamicTypeSize(.small ... .xxxLarge)
                        largeTextFace(text.lit, text.shortEvent).ownType().dynamicTypeSize(.small ... .xxxLarge)
                        largeTextFace(text.lit, text.shortEvent, side: 30).ownType().dynamicTypeSize(.small ... .xxxLarge)
                        largeTextFace(text.lit, text.shortEvent, side: 30).ownType().dynamicTypeSize(.small ... .xxLarge)
                        smallFace.ownType().dynamicTypeSize(.small ... .xLarge)
                    }
                } else { smallFace.dynamicTypeSize(.small ... .xLarge) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var smallFace: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Text("The Moon").textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.medium)).tracking(Lettering.spaced ? 0.8 : 0).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.75).overSky()
                Spacer(minLength: 4)
            }
            disc(58).frame(width: 58, height: 58).frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 2)
            Text(entry.moon.phase.name).font(.system(.subheadline, design: .serif)).lineLimit(1).minimumScaleFactor(0.75).overSky()
            // A line too long for the face loses a part before any letter is cut: whether it is up, then the park's name.
            ViewThatFits(in: .horizontal) {
                Text(text.litNow).lineLimit(1)
                Text(text.lit).lineLimit(1).minimumScaleFactor(0.75)
            }.font(.caption2).foregroundStyle(muted).contentTransition(.counting(reduced:reduceMotion)).overSky()
            if let event=text.event, let short=text.shortEvent {
                ViewThatFits(in: .horizontal) {
                    Text(event).lineLimit(1)
                    Text(short).lineLimit(1).minimumScaleFactor(0.75)
                }.font(.caption2).overSky()
            }
        }
    }
    /// The small widget at larger text: the disc, then its three lines whole, wrapped between words, never shrunk or cut.
    private func largeTextFace(_ lit: String, _ event: String?, side: CGFloat = 44) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            disc(side).frame(width: side, height: side).frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 2)
            WholeWords(entry.moon.phase.name) { $0.font(.system(.subheadline, design: .serif)) }.fixedSize(horizontal: false, vertical: true).overSky()
            WholeWords(lit) { $0.font(.caption2).foregroundStyle(muted) }.fixedSize(horizontal: false, vertical: true).contentTransition(.counting(reduced:reduceMotion)).overSky()
            if let event { WholeWords(event) { $0.font(.caption2) }.fixedSize(horizontal: false, vertical: true).overSky() }
        }
    }
    /// The phase as Nyx draws it, turned for the southern sky.
    private var symbol: some View { MoonGlyph(phase: entry.moon.phase, southern: southern) }
    private func disc(_ side: CGFloat) -> some View {
        WidgetMoon(phase: entry.moon.phase, southern: southern, park: entry.park?.id, night: entry.night, side: side, palette: look.palette)
            .modifier(NightVisionFilter(enabled: nightVision, red: look.red))
    }
    /// "Waxing crescent, 23 percent lit. The Moon is up. Moonset at 11:40 PM, Joshua Tree."
    var summary: String { text.spoken }
}
#Preview("Moon widget") {
    let park=(try? ParkData.load())?.first { $0.id == "jotr" }
    HStack(spacing: 20) {
        MoonWidgetView(previewFamily: .systemSmall, entry: MoonEntry(date: .now, park: park, nightVision: false)).frame(width: 158, height: 158).background(.black)
        MoonWidgetView(previewFamily: .accessoryCircular, entry: MoonEntry(date: .now, park: park, nightVision: false)).frame(width: 68, height: 68)
    }.padding().background(Color(white: 0.2))
}
#Preview("Moon widget, larger text") {
    let park=(try? ParkData.load())?.first { $0.id == "jotr" }
    HStack(spacing: 20) {
        ForEach([DynamicTypeSize.xxLarge, .xxxLarge, .accessibility5], id: \.self) { size in
            MoonWidgetView(previewFamily: .systemSmall, entry: MoonEntry(date: .now, park: park, nightVision: false)).frame(width: 138, height: 138).background(.black).dynamicTypeSize(size)
        }
    }.foregroundStyle(.white).padding().background(Color(white: 0.2))
}
#Preview("Moon widget, Lock Screen rectangle") {
    let library=(try? ParkData.load()) ?? []
    VStack(alignment: .leading, spacing: 16) {
        // A park's next rise or set; a longer name that may give way to the time alone; far north; no park.
        ForEach(["jotr", "grsa", "gaar"], id: \.self) { id in
            MoonWidgetView(previewFamily: .accessoryRectangular, entry: MoonEntry(date: .now, park: library.first { $0.id == id }, nightVision: false)).frame(width: 160, height: 72)
        }
        MoonWidgetView(previewFamily: .accessoryRectangular, entry: MoonEntry(date: .now, park: nil, nightVision: false)).frame(width: 160, height: 72)
    }.foregroundStyle(.white).padding().background(Color(white: 0.2))
}
#Preview("Moon widget, place no longer saved") {
    HStack(spacing: 20) {
        MoonWidgetView(previewFamily: .systemSmall, entry: MoonEntry(date: .now, park: nil, nightVision: false, unsaved: "Eifel")).frame(width: 158, height: 158).background(.black)
        MoonWidgetView(previewFamily: .accessoryRectangular, entry: MoonEntry(date: .now, park: nil, nightVision: false, unsaved: "Eifel")).frame(width: 160, height: 72)
    }.foregroundStyle(.white).padding().background(Color(white: 0.2))
}
