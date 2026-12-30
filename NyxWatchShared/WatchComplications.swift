import SwiftUI
import WidgetKit

/// One moment on the wrist: the night Tonight would show, and what happens next.
nonisolated struct WatchSkyEntry: TimelineEntry, Sendable {
    let date: Date
    let night: Night?
    let next: NightMilestone?
    let nightVision: Bool
    /// Smart Stack ranking, kept as plain values so the entry stays Sendable.
    var rank: (score: Float, duration: TimeInterval)?
    /// The shown park's closure from the iPhone's last park update, worded as on the iPhone.
    var closure: String? = nil
    /// Where no closure stands, the shown park's danger alert from that update (`WatchContext.danger`).
    var danger: String? = nil
    /// The shown national park's closures are not known: park alerts off on iPhone, or no park update
    /// covering it (`WatchContext.closuresUnchecked`).
    var unchecked = false
    /// The shown park's clouds come from a forecast at least 36 hours old at this entry
    /// (`CloudSource.lifetime`): still scored (eased toward usual clouds, or as it stands where the
    /// place has none), but worth refreshing.
    var cloudsOld = false
    /// The face is set to a saved spot or world place the iPhone no longer sends: it says so, rather
    /// than showing another place.
    var unsaved = false
    /// The iPhone runs a Nyx whose parks, usual clouds or scoring rules differ from this watch's
    /// (`WatchContext.dataDiffers`): the score may differ from the iPhone's, and the face says so.
    var dataDiffers = false
    /// "Cloud forecasts" is off on the iPhone (`WatchContext.forecastsOff`): an old forecast names the
    /// switch rather than asking to refresh.
    var forecastsOff = false
    /// The face's place is a saved spot whose clouds the iPhone does not fetch (`WatchContext.spotCloudsOff`):
    /// its old forecast asks for nothing.
    var spotCloudsOff = false
    /// What the face says beneath the score, in the iPhone widgets' order (`FaceNote`): a danger alert,
    /// closures not checked, then the data. Never a danger alert beside a closure.
    var notes: [FaceNote] {
        FaceNote.notes(cloudsOld: cloudsOld, dataDiffers: dataDiffers, forecastsOff: forecastsOff, spotCloudsOff: spotCloudsOff,
                       danger: shownDanger, unchecked: closure == nil && unchecked)
    }
    /// The danger alert the face draws where a closure would stand (`DangerLine`): only where none does.
    var shownDanger: String? { closure == nil ? danger : nil }
    /// What stands beside the score about getting in, in the order every device uses (`AccessLine`): that the park
    /// closes every night, then its closure or danger alert. A face with one line draws the first, one with two the
    /// first two. "Closures not checked", last in that order, is the first of the notes after it.
    var access: [AccessLine] { night.map { AccessLine.lines($0.park, closure: closure, danger: shownDanger) } ?? [] }
    var relevance: TimelineEntryRelevance? { rank.map { TimelineEntryRelevance(score: $0.score, duration: $0.duration) } }
}

/// The wearer's colour choice as the complications read it: At dusk is decided per entry, by the Sun
/// at the iPhone's At-dusk place (`WatchContext.duskPlace`) or, before one is sent, at that entry's
/// park, so a face turns red at civil dusk with the app and the phone.
nonisolated struct WristLook: Sendable {
    let choice: PaletteChoice
    let phone: Bool?
    var dusk: Park? = nil
    static var current: WristLook {
        let context = WatchSky.readContext()
        return WristLook(choice: WatchSky.palette, phone: context?.nightVision, dusk: context?.duskPlace)
    }
    /// Placeholders and the face gallery: red, as at a dark site.
    static let red = WristLook(choice: .red, phone: nil)
    func nightVision(park: Park?, at date: Date) -> Bool { choice.nightVision(phone: phone, park: park, dusk: dusk, at: date) }
}

/// Colours every Nyx complication shares. In full colour they follow the palette: amber for the score's
/// number and a live countdown alone; the gauge's ring, the Moon, the marks and all other words are
/// starlight, as on the iPhone's Lock Screen. In the tinted
/// (accented) and vibrant face modes there are no opacity levels, because the system maps
/// luminance itself and stacked opacities turn to mud: everything is one ink, and the score with its
/// gauge, a face's one mark or countdown and a park's closure join the accent group (`widgetAccentable`),
/// whatever their full-colour ink. Increase Contrast lifts the quieter text
/// as the app's palette does (`NyxPalette.muted`): 0.9 instead of 0.72, and red at full strength.
/// The red itself is the app's (`NightLook`): the brighter one under Increase Contrast or when
/// chosen on iPhone (`WatchSky.brighterRed`), as on every other surface.
struct WristInk {
    let mode: WidgetRenderingMode
    let look: NightLook
    init(nightVision: Bool, mode: WidgetRenderingMode, contrast: ColorSchemeContrast = .standard, brighterRed: Bool = WatchSky.brighterRed) {
        self.mode = mode
        look = NightLook(nightVision: nightVision, brighterRed: brighterRed, highContrast: contrast == .increased)
    }
    var nightVision: Bool { look.nightVision }
    var highContrast: Bool { look.highContrast }
    var layered: Bool { mode == .fullColor }
    /// A circular complication's backing disc: the system's, except in full colour with night vision on,
    /// where the system's grey disc was the one shape on a red face that was not red. A dim disc of the ink there.
    @ViewBuilder var disc: some View {
        if nightVision && layered { Circle().fill(ink.opacity(0.18)) } else { AccessoryWidgetBackground() }
    }
    var ink: Color { look.ink }
    var accent: Color { nightVision || !layered ? ink : look.accent }
    /// A closure's warning glyph: the app's warm red in full colour (`NyxPalette.cautionColor`), so
    /// amber stays the score's; ink in night vision and wherever the face is tinted.
    var caution: Color { nightVision || !layered ? ink : NyxPalette.cautionColor }
    var mutedOpacity: Double { NyxPalette.mutedOpacity(nightVision: nightVision, highContrast: highContrast) }
    var muted: Color { layered ? ink.opacity(mutedOpacity) : ink }
}

/// Builds complication timelines on the watch from the snapshot the watch app wrote: the same
/// parks, forecasts and engine as Tonight, so the face and the app never disagree.
nonisolated enum WatchTimeline {
    static func sky(_ park: Park, evening: Date, cache: inout [String: SkyConditions]) -> SkyConditions {
        let key = "\(park.id)-\(Int(evening.timeIntervalSince1970))"
        let sky = cache[key] ?? AstronomyEngine().conditions(for: park, on: evening)
        cache[key] = sky
        return sky
    }
    /// The park Tonight would show at `date`: the darkest of the snapshot's parks, ties broken as
    /// on the iPhone (`NightPlanner.best`). For a timeline: each park's night is scored once
    /// (`scored`, by park and evening) and reused at every entry, since the snapshot holds still.
    /// Only whether a night lies beyond the forecast depends on the moment
    /// (`NightPlanner.beyondForecast`), so that is worked out again. The watch's details carry no
    /// models' spread (`CompactDetail`), the one other input read against the moment.
    static func best(at date: Date, snapshot: SavedSkySnapshot?, cache: inout [String: SkyConditions], scored: inout [String: Night]) -> Night? {
        var nights: [Night] = []
        for park in snapshot?.parks ?? [] {
            let evening = park.currentNight(at: date), forecast = snapshot?.forecasts[park.id], detail = snapshot?.details?[park.id]
            let key = "\(park.id)-\(Int(evening.timeIntervalSince1970))"
            if var night = scored[key] {
                night.beyondForecast = NightPlanner.beyondForecast(night, forecast: forecast, detail: detail, now: date)
                nights.append(night)
                continue
            }
            let night = WatchSky.night(park, evening: evening, forecast: forecast, detail: detail, now: date, sky: sky(park, evening: evening, cache: &cache),
                                       climate: snapshot?.climate ?? .shared)
            scored[key] = night
            nights.append(night)
        }
        return NightPlanner.best(nights)
    }
    /// `alerts`: the context the iPhone last sent, for the shown park's danger alert and whether its
    /// closures are known (the closure itself is the snapshot's). `live`: a face someone wears, where no
    /// context at all means the iPhone has never sent one, so a national park's closures are not checked
    /// (`WatchContext.closuresUnchecked(_:from:)`); false in the gallery, placeholders and previews, whose
    /// sample sky says nothing of closures.
    static func entry(at date: Date, snapshot: SavedSkySnapshot?, look: WristLook, dataDiffers: Bool = false, forecastsOff: Bool = false,
                      alerts: WatchContext? = nil, live: Bool = false, cache: inout [String: SkyConditions]) -> WatchSkyEntry {
        var scored: [String: Night] = [:]
        return entry(at: date, snapshot: snapshot, look: look, dataDiffers: dataDiffers, forecastsOff: forecastsOff, alerts: alerts, live: live, cache: &cache, scored: &scored)
    }
    static func entry(at date: Date, snapshot: SavedSkySnapshot?, look: WristLook, dataDiffers: Bool = false, forecastsOff: Bool = false,
                      alerts: WatchContext? = nil, live: Bool = false, cache: inout [String: SkyConditions], scored: inout [String: Night]) -> WatchSkyEntry {
        let best = best(at: date, snapshot: snapshot, cache: &cache, scored: &scored)
        let next = best.flatMap { NightMilestone.next(after: date, in: $0.sky) }
        return WatchSkyEntry(date: date, night: best, next: next, nightVision: look.nightVision(park: best?.park, at: date), rank: best.map { rank(for: $0, at: date) },
                             closure: best.flatMap { snapshot?.closures[$0.park.id] },
                             danger: best.flatMap { alerts?.danger($0.park) }, unchecked: best.map { (live || alerts != nil) && WatchContext.closuresUnchecked($0.park, from: alerts) } ?? false,
                             cloudsOld: best.map { cloudsOld($0.park, forecast: snapshot?.forecasts[$0.park.id], detail: snapshot?.details?[$0.park.id], at: date) } ?? false,
                             dataDiffers: dataDiffers, forecastsOff: forecastsOff, spotCloudsOff: best.map { alerts?.spotCloudsOff($0.park) ?? false } ?? false)
    }
    /// The face's "No recent forecast", when the watch app's line says it (`CloudSource.faceOld`).
    static func cloudsOld(_ park: Park, forecast: Forecast?, detail: ForecastDetail?, at date: Date) -> Bool {
        CloudSource.faceOld(park, forecast: forecast?.updated, layers: detail?.layers?.updated, at: date)
    }
    /// When the clouds the park's score counts were issued, as the watch app reads it (`CloudSource.issued`).
    static func issued(_ park: Park, forecast: Forecast?, detail: ForecastDetail?) -> Date? {
        CloudSource.issued(park, forecast: forecast?.updated, layers: detail?.layers?.updated)
    }
    static func issued(_ park: Park, snapshot: SavedSkySnapshot?) -> Date? {
        issued(park, forecast: snapshot?.forecasts[park.id], detail: snapshot?.details?[park.id])
    }
    /// When each snapshot park's clouds turn old within the next day, so the face says so on time.
    static func ageMoments(from now: Date, snapshot: SavedSkySnapshot?) -> [Date] {
        (snapshot?.parks.compactMap { issued($0, snapshot: snapshot)?.addingTimeInterval(CloudSource.lifetime) } ?? []).filter { $0 > now && $0 < now.addingTimeInterval(86400) }
    }
    /// Moments a complication must redraw at besides the hour: Automatic changing colour at the
    /// snapshot's parks over the next day.
    static func paletteMoments(from now: Date, snapshot: SavedSkySnapshot?, look: WristLook) -> [Date] {
        guard look.choice == .automatic else { return [] }
        return (look.dusk.map { [$0] } ?? snapshot?.parks ?? []).flatMap { WristSky.paletteChanges(at: $0, from: now, to: now.addingTimeInterval(WristSky.dayAhead)) }
    }
    /// The Tonight complication set to a place no longer saved: words alone, until the face is set to another place
    /// (or the place is saved again, which reloads every timeline), and red on time as every other face is.
    /// Under At dusk it redraws when the colour changes at the iPhone's At-dusk place, or by the hour while the
    /// watch goes by its own clock (`PaletteChoice.nightVision`), and is asked for again in a day; any other
    /// choice holds until something changes it, which reloads the faces.
    static func unsaved(from now: Date, look: WristLook) -> Timeline<WatchSkyEntry> {
        func entry(_ date: Date) -> WatchSkyEntry { WatchSkyEntry(date: date, night: nil, next: nil, nightVision: look.nightVision(park: nil, at: date), unsaved: true) }
        guard look.choice == .automatic else { return Timeline(entries: [entry(now)], policy: .never) }
        let moments = look.dusk == nil ? followMoments(from: now, snapshot: nil) : Set(paletteMoments(from: now, snapshot: nil, look: look))
        return Timeline(entries: ([now]+moments.sorted()).map(entry), policy: .after(now.addingTimeInterval(WristSky.dayAhead)))
    }
    /// The moments over the next day at which the park a face follows may change: every hour, and a
    /// second past each park's sunrise, when its night turns over (`Park.nightTurnovers`). Every
    /// timeline here starts from these and picks the park again at each entry, so faces never mix parks.
    static func followMoments(from now: Date, snapshot: SavedSkySnapshot?) -> Set<Date> {
        let hour = Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        var moments = Set((0..<24).map { hour.addingTimeInterval(Double($0)*3600) })
        for park in snapshot?.parks ?? [] { moments.formUnion(park.nightTurnovers(from: now, to: now.addingTimeInterval(86400))) }
        return moments
    }
    /// A timeline asked for again after its last entry, and never sooner than an hour from now
    /// (a face with nothing to follow yet has only `now`, and must not be asked for again at once).
    static func timeline<Entry: TimelineEntry>(_ entries: [Entry], now: Date) -> Timeline<Entry> {
        Timeline(entries: entries, policy: .after(max(entries.last?.date ?? now, now.addingTimeInterval(3600))))
    }
    /// The same, ending at `until` when it comes first: what the face follows changes then
    /// (`WatchSky.faces`), so the timeline is made again there rather than running on, even when
    /// the hour's floor would otherwise ask later.
    static func timeline<Entry: TimelineEntry>(_ entries: [Entry], now: Date, until end: Date?) -> Timeline<Entry> {
        guard let end, end > now else { return timeline(entries, now: now) }
        let after = max(entries.last?.date ?? now, now.addingTimeInterval(3600))
        return Timeline(entries: entries.filter { $0.date < end }, policy: .after(min(after, end)))
    }
    /// Entries now, at every milestone of the next day (so "next" turns over on time), whenever the
    /// followed park may change (`followMoments`), and hourly. Countdown text updates itself in between.
    static func entries(from now: Date, snapshot: SavedSkySnapshot?, look: WristLook, dataDiffers: Bool = false, forecastsOff: Bool = false,
                        alerts: WatchContext? = nil, live: Bool = false) -> [WatchSkyEntry] {
        var cache: [String: SkyConditions] = [:], scored: [String: Night] = [:]
        let first = entry(at: now, snapshot: snapshot, look: look, dataDiffers: dataDiffers, forecastsOff: forecastsOff, alerts: alerts, live: live, cache: &cache, scored: &scored)
        var moments = followMoments(from: now, snapshot: snapshot)
        moments.formUnion(paletteMoments(from: now, snapshot: snapshot, look: look))
        moments.formUnion(ageMoments(from: now, snapshot: snapshot))
        for park in snapshot?.parks ?? [] {
            for offset in 0..<2 {
                let sky = Self.sky(park, evening: park.date(park.currentNight(at: now), addingDays: offset), cache: &cache)
                for milestone in NightMilestone.list(for: sky) where milestone.date > now && milestone.date < now.addingTimeInterval(86400) {
                    moments.insert(milestone.date)
                }
                if let start = duskWindow(sky: sky)?.start, start > now, start < now.addingTimeInterval(86400) { moments.insert(start) }
            }
        }
        return [first] + moments.sorted().map { entry(at: $0, snapshot: snapshot, look: look, dataDiffers: dataDiffers, forecastsOff: forecastsOff, alerts: alerts, live: live, cache: &cache, scored: &scored) }
    }
    /// From 45 minutes before sunset to the end of true darkness: when a stargazer wants Nyx on the wrist.
    /// Deliberately not `NightPlanner.duskWindow` (the iPhone's: 90 minutes before sunset to an hour
    /// into true darkness). Both share `NightPlanner.worthSurfacing`, so they agree on which nights;
    /// only the hours differ, because the iPhone is for setting out and the wrist stays useful at the
    /// park all night.
    static func duskWindow(sky: SkyConditions) -> DateInterval? {
        guard let begin = sky.sunset ?? sky.darkStart else { return nil }
        let start = begin.addingTimeInterval(-45*60)
        let end = sky.darkEnd ?? sky.sunrise ?? begin.addingTimeInterval(3*3600)
        return end > start ? DateInterval(start: start, end: end) : nil
    }
    /// Smart Stack ranking: relevant around dusk on a night the iPhone would surface too
    /// (`NightPlanner.worthSurfacing`: Good with a forecast, Excellent without), more so the darker the night.
    static func rank(for night: Night, at date: Date) -> (score: Float, duration: TimeInterval) {
        guard NightPlanner.worthSurfacing(night), let window = duskWindow(sky: night.sky), window.contains(date) else { return (0, 0) }
        return (Float(night.score.value)/100, window.end.timeIntervalSince(date))
    }
}

/// "True darkness in 1 hr, 10 min". In a complication (`now` nil) the time updates itself; in the
/// app it is written for `now` and refreshed by the screen's minute timeline, which keeps
/// self-updating time text out of the app's paged views (it looped layout there on watchOS 27).
/// A complication's line has room for about twenty characters once the duration is on it, so
/// there the two long names give way to the short ones the inline complication already uses
/// ("Dark in 1 hr, 10 min", "Dawn in 5 min"); the app keeps the full words. The moments are named as
/// the iPhone's field mode and Live Activity name them (`FieldNight`): Sunset, True darkness,
/// Moonrise, Moonset, Dawn twilight, Sunrise. `short` and `width` are the app's narrower forms, for
/// a line that would otherwise cut the duration (`Countdown`).
func countdownText(_ milestone: NightMilestone, now: Date? = nil, short: Bool = false,
                   width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> Text {
    let reference = now.map { Text(verbatim: inDuration(until: milestone.date, from: $0, width: width)) }
        ?? Text(.currentDate, format: .reference(to: milestone.date, allowedFields: [.hour, .minute]))
    let compact = now == nil || short
    return switch milestone.kind {
    case .sunset: Text("Sunset \(reference)")
    case .darkStart: compact ? Text("Dark \(reference)") : Text("True darkness \(reference)")
    case .moonrise: Text("Moonrise \(reference)")
    case .moonset: Text("Moonset \(reference)")
    case .darkEnd: compact ? Text("Dawn \(reference)") : Text("Dawn twilight \(reference)")
    case .sunrise: Text("Sunrise \(reference)")
    }
}

/// "in 42 min", rounded up to the minute so it never reads "in 0 min" before the moment. Narrow
/// units ("2h 46min") hold together, so a line that has to wrap never splits the duration.
func inDuration(until date: Date, from now: Date, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String {
    let minutes = max(1, Int((date.timeIntervalSince(now)/60).rounded(.up)))
    var span = Duration.seconds(minutes*60).formatted(.units(allowed: [.hours, .minutes], width: width, maximumUnitCount: 2))
    if width == .narrow { span = span.replacingOccurrences(of: " ", with: "\u{00A0}") }
    return String(localized: "in \(span)")
}

struct WatchComplicationView: View {
    @Environment(\.widgetFamily) private var systemFamily
    var previewFamily: WidgetFamily?
    let entry: WatchSkyEntry
    /// Next moment as a clock time instead of a self-updating countdown, for cards built once.
    var clockTimes = false
    /// "Closes at night", where the whole line does not fit under the park's name; named here so a test can see where it stands.
    var closingShort = NightGate.shortLine
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fontResolutionContext) private var fonts
    /// The least a closure, danger alert or closing line shrinks to: 9 pt of the caption 2 it is set in. Where even
    /// that does not fit, the line wraps or is cut.
    private var least: CGFloat { 9/max(9, Font.caption2.resolve(in: fonts).pointSize) }
    private var family: WidgetFamily { previewFamily ?? systemFamily }
    private var colors: WristInk { WristInk(nightVision: entry.nightVision, mode: renderingMode, contrast: contrast) }
    private var ink: Color { colors.ink }
    private var accent: Color { colors.accent }
    private var caution: Color { colors.caution }
    private var muted: Color { colors.muted }
    var body: some View {
        Group {
            if let night = entry.night {
                switch family {
                case .accessoryCircular: circular(night)
                case .accessoryCorner: corner(night)
                case .accessoryInline: inline(night)
                default: rectangular(night)
                }
            } else if entry.unsaved { unsaved } else { empty }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.night.map(summary) ?? (entry.unsaved ? String(localized: "This place is no longer saved in Nyx.")+" "+String(localized: "Edit the complication to choose another place.")
                                                          : String(localized: "Nyx. Choose a place in Nyx on Apple Watch.")))
        .containerBackground(for: .widget) { Color.black }
        // A tap opens this park on this night, not whatever Tonight would show.
        .widgetURL(entry.night.flatMap { WatchLink(park: $0.park, evening: $0.sky.evening).url })
    }
    private func circular(_ night: Night) -> some View {
        // The system's open ring echoes the app's celestial gauge; the Moon sits in its opening.
        Gauge(value: Double(night.score.value), in: 0...100) {
            // Coloured explicitly: the label otherwise renders white, the one bright thing on a red face.
            // The first line about getting in takes the Moon's place: it stands beside the score on every surface.
            // A closure's mark is in the warning's red, a danger alert's and the nightly closing's in ink.
            if let line = entry.access.first { Image(systemName: line.ringSymbol).foregroundStyle(tone(line)) }
            else { MoonSymbol(night: night).foregroundStyle(muted) }
        } currentValueLabel: {
            // Two digits inside a fixed ring: shrink rather than spill over the arc, as on the iPhone's Lock Screen.
            Text(night.score.value, format: .number).scoreNumeral(.title3, accent: accent).minimumScaleFactor(0.6).widgetAccentable()
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(night.score.value)))
        }
        .gaugeStyle(.accessoryCircular).tint(ink).foregroundStyle(ink).widgetAccentable()
    }
    private func corner(_ night: Night) -> some View {
        // The numeral once, in the corner; the curved gauge alone carries the fill, without end labels.
        Text(night.score.value, format: .number).scoreNumeral(.title2, accent: accent).widgetAccentable()
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(night.score.value)))
            .widgetLabel {
                // The first line about getting in takes the curved label from the gauge: the numeral stays, the
                // line is read first, in its own words, cut by the curve ("Closure alert" alone read as the whole park closed).
                if let line = entry.access.first {
                    Text("\(mark(line)) \(Text(access: line))").foregroundStyle(ink).widgetAccentable()
                } else {
                    Gauge(value: Double(night.score.value), in: 0...100) { Text(night.score.band.label) }.tint(ink).widgetAccentable()
                }
            }
    }
    private func inline(_ night: Night) -> some View {
        // Inline is one short line: the next moment's clock time reads at a glance and never goes stale.
        // The first line about getting in outranks it, in one short form with its own mark.
        Group {
            if let line = entry.access.first { Text("\(Image(systemName: line.symbol)) \(ClosureLine.inline(score: night.score.value, closure: line.text))") }
            // The park's clock, with its zone where it is not this watch's (`zonedTime`).
            // Where a face has less room than the words (a park's zone, a longer language), the moment's mark
            // stands for its word, then the score and band alone: never a time cut short.
            else if let next = entry.next {
                ViewThatFits(in: .horizontal) {
                    Text("\(night.score.value) · \(next.shortTitle) at \(night.park.zonedTime(next.date))")
                    Text("\(String(night.score.value)) \(Text("\(Image(systemName: next.symbol)) \(night.park.zonedTime(next.date))"))")
                    Text("\(String(night.score.value)) \(night.score.band.label)")
                }
            }
            else { Text("\(night.score.value) \(night.score.band.label) · \(night.park.shortName)") }
        }.foregroundStyle(ink)
    }
    /// The score large at the left, the size of the Moon on the Moon's card, and up to three short lines
    /// beside it: the place, the band with what the clouds rest on, then what the face most needs to say.
    /// Each line shrinks, to three quarters at the least, and the band with its basis gives way to its one
    /// word ("Schlecht, übliche Bewölkung", "Schätzung"). The score gives up a size only to a note that would
    /// still be cut beside it ("Closures not checked" beside 100 on the narrowest card), or where even "Closes at
    /// night" would shrink too far.
    private func rectangular(_ night: Night) -> some View {
        ViewThatFits(in: .horizontal) {
            card(night, numeral: .title)
            // Short of room, "Closes at night" keeps the score its size.
            if entry.access.first == .closesAtNight { card(night, numeral: .title, shortClosing: true) }
            card(night, numeral: .title2, shortClosing: true)
            if entry.access.isEmpty || entry.access.first == .closesAtNight { card(night, numeral: .title3, shortClosing: true) }
        }
        .foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func card(_ night: Night, numeral: Font.TextStyle, shortClosing: Bool = false) -> some View {
        HStack(spacing: 7) {
            Text(night.score.value, format: .number).scoreNumeral(numeral, accent: accent).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .widgetAccentable().contentTransition(reduceMotion ? .opacity : .numericText(value: Double(night.score.value)))
            ZStack(alignment: .leading) {
                // Unseen: the note alone decides the score's size; the lines below take what width is left.
                if entry.access.first == .closesAtNight {
                    nightlyEdge(FitsFrom(0.75) { nightlyWords(shortClosing) }).font(.caption2).hidden().frame(height: 0)
                } else if entry.access.isEmpty, let note = extraNotes.first {
                    FitsFrom(0.75) { Text(note.short) }.font(.caption2).hidden().frame(height: 0)
                }
                lines(night).ownType().frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    /// The notes with a line of their own: never the danger alert, drawn where a closure would stand.
    private var extraNotes: [FaceNote] { entry.notes.filter { $0.danger == nil } }
    private func bandLine(_ night: Night) -> some View {
        ViewThatFits(in: .horizontal) {
            FitsFrom(0.75) { Text(night.faceBand) }
            FitsFrom(0.75) { Text(night.faceShortBand) }
        }
    }
    /// What fits of the lines, dropped in this order: the next moment, the second note, the first. The lines about getting
    /// in (`AccessLine`: the nightly closing, a closure, a danger alert) outlast them all: a closure's or danger alert's
    /// words whole before anything but the score (`alertSteps`), never a bare mark or "Closure alert", which reads as the
    /// whole park; VoiceOver has it all.
    @ViewBuilder private func lines(_ night: Night) -> some View {
        let notes = extraNotes, first = Array(notes.prefix(1))
        let two = Array(entry.access.prefix(2)), one = Array(two.prefix(1)), closes = one == [.closesAtNight]
        if let alert = two.first(where: Self.isAlert) {
            // A closure or a danger alert: its words whole wherever they fit at 9 pt or more (`alertSteps`).
            let steps = Self.alertSteps(full: Font.caption2.resolve(in: fonts).pointSize, closes: closes, notes: notes.count, next: entry.next != nil)
            ViewThatFits(in: .vertical) {
                ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                    column(night, band: step.band, name: step.name, access: step.closing == nil ? [alert] : [.closesAtNight, alert], accessLines: step.lines,
                           alertPoint: step.point, notes: Array(notes.prefix(step.notes)), shortClosing: step.closing == true, tight: step.tight, showsNext: step.next)
                }
            }
        } else if !two.isEmpty {
            // "Park closes at night" alone (the watch draws no "Closures not checked" here). "Closes at night" under the
            // park's name says what the whole line says, so it keeps the notes and then what the score rests on; the whole
            // line stands where it costs neither, though it may cost the next moment.
            ViewThatFits(in: .vertical) {
                column(night, access: two, notes: notes, showsNext: true)
                column(night, access: two, notes: notes)
                column(night, access: two, notes: notes, shortClosing: true, showsNext: true)
                column(night, access: two, notes: notes, shortClosing: true)
                column(night, access: two, notes: first)
                column(night, access: two, notes: first, shortClosing: true)
                column(night, access: two)
                column(night, access: two, shortClosing: true)
                column(night, access: two, shortClosing: true, tight: 1)
                column(night, access: two, shortClosing: true, tight: 2)
                column(night, band: false, access: two)
                column(night, band: false, access: two, shortClosing: true)
                column(night, band: false, access: two)
            }
        } else {
            ViewThatFits(in: .vertical) {
                column(night, notes: notes, showsNext: true)
                column(night, notes: notes)
                column(night, notes: first)
                if !first.isEmpty {
                    column(night, notes: first, tight: 1)
                    column(night, notes: first, tight: 2)
                }
                column(night)
            }
        }
    }
    /// `name: false` leaves out the park's name, only for a closure or danger alert that is otherwise cut (`alertSteps`).
    /// `alertPoint`: a closure or danger alert set at that size, whole, or cut at `accessLines` lines.
    /// Its type is its own (`ownType`): the card holds up to thirteen of these, one `ViewThatFits` inside another.
    private func column(_ night: Night, band: Bool = true, name: Bool = true, access: [AccessLine] = [], accessLines: Int? = nil, alertPoint: CGFloat? = nil, notes: [FaceNote] = [],
                        shortClosing: Bool = false, tight: CGFloat? = nil, showsNext: Bool = false) -> AnyView {
        // `tight`: three lines on the lowest card, a 40 mm watch's, about 49 points high inside its margins: the name at the
        // size of the lines under it, and the lines that much closer.
        VStack(alignment: .leading, spacing: -(tight ?? 0)) {
            if name { WristParkName(park: night.park).font(.system(tight == nil ? .headline : .caption2, design: .serif)) }
            if band { bandLine(night).foregroundStyle(muted) }
            // Measured at full height, so a closure that would need cutting takes the band's line first.
            ForEach(access, id: \.self) { line in
                if line == .closesAtNight {
                    nightlyLine(short: shortClosing).widgetAccentable()
                } else if let alertPoint {
                    // The caption 2's size or smaller, never under 9 pt, from the face's own text size (`alertSteps`).
                    alertWords(line).font(.system(size: alertPoint, weight: .medium)).lineLimit(accessLines).widgetAccentable().fixedSize(horizontal: false, vertical: true)
                } else {
                    // The mark stands in the line, so the words below it have the whole width.
                    alertWords(line).lineLimit(accessLines).minimumScaleFactor(accessLines == 1 ? max(0.8, least) : 1)
                        .fontWeight(.medium).widgetAccentable().fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(notes, id: \.self) { Text($0.short).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.75) }
            if showsNext, let next = entry.next {
                // Short of room, the moment's mark stands for its word, as inline: never a time cut short.
                ViewThatFits(in: .horizontal) {
                    FitsFrom(0.8) { if clockTimes { Text("\(next.title) at \(night.park.zonedTime(next.date))") } else { countdownText(next) } }
                    FitsFrom(0.8) { Text("\(Image(systemName: next.symbol)) \(night.park.zonedTime(next.date))") }
                }
            }
        }
        .font(.caption2).frame(maxWidth: .infinity, alignment: .leading).ownType()
    }
    /// A line about getting in other than the nightly closing: its mark in the line, so the words below it have the whole
    /// width, and a Park Service alert's words set as English (`Text(access:)`).
    private func alertWords(_ line: AccessLine) -> Text { Text("\(mark(line)) \(Text(access: line).foregroundStyle(ink))") }
    /// A closure or a danger alert: the Park Service's words, which the card keeps whole before anything but the score.
    static func isAlert(_ line: AccessLine) -> Bool {
        switch line {
        case .closure, .danger: true
        case .closesAtNight, .unchecked: false
        }
    }
    /// One way to lay out the card beside a closure or danger alert (`alertSteps`).
    struct AlertStep: Hashable {
        var next = false
        /// How many of the notes (`extraNotes`) stand.
        var notes = 0
        var band = true
        /// "Park closes at night" above the alert: nil, none; false, the whole line; true, "Closes at night".
        var closing: Bool?
        var name = true
        /// The alert's size in points.
        var point: CGFloat
        var tight: CGFloat?
        /// Where the alert is cut: nil, never.
        var lines: Int?
    }
    /// The card's layouts beside a closure or danger alert, in the order `ViewThatFits` tries them. The alert's words stay
    /// whole wherever they fit at 9 pt or more: first at the caption 2's own size, then at nine tenths and 82 % of it, never
    /// under 9 pt, before anything else gives way, and what gives way does so in this order: the next moment, the notes,
    /// the band and what the score rests on, "Park closes at night" (shortened to "Closes at night" first), then the park's
    /// name. The score never goes. Only where none of that holds it whole is it cut, at 9 pt, on as many lines as fit
    /// under the park's name (VoiceOver and the park's page have all of it). `full`: the caption 2's size at the face's
    /// text size.
    static func alertSteps(full: CGFloat, closes: Bool, notes: Int, next: Bool) -> [AlertStep] {
        var points = [full]
        for share in [0.9, 0.82] where full*share >= 9 && full*share < (points.last ?? full)-0.25 { points.append(full*share) }
        if full > 9.25 && (points.last ?? full) > 9.25 { points.append(9) }
        let closings: [Bool?] = closes ? [false, true] : [nil]
        var steps: [AlertStep] = []
        func add(next: Bool = false, notes: Int = 0, band: Bool = true, closing: [Bool?] = closings, name: Bool = true, tight: [CGFloat?] = [nil]) {
            for point in points { for squeeze in tight { for kept in closing {
                steps.append(AlertStep(next: next, notes: notes, band: band, closing: kept, name: name, point: point, tight: squeeze))
            } } }
        }
        if next { add(next: true, notes: notes) }
        if notes > 0 { add(notes: notes) }
        if notes > 1 { add(notes: 1) }
        add(tight: [nil, 1, 2])
        add(band: false, tight: [nil, 1, 2])
        if closes { add(band: false, closing: [nil], tight: [nil, 1, 2]) }
        add(band: false, closing: [nil], name: false, tight: [nil, 2])
        // Cut, at 9 pt or the caption 2's size where that is smaller, under the park's name.
        for lines in [4, 3, 2, 1] { steps.append(AlertStep(band: false, closing: nil, point: min(9, full), tight: 2, lines: lines)) }
        return steps
    }
    /// A closure's mark takes the caution colour; a danger alert's, and that of a park that closes every night, are in ink.
    private func tone(_ line: AccessLine) -> Color { if case .closure = line { caution } else { ink } }
    /// "Park closes at night" under the park's name: whole on one line, shrunk to three quarters at the least, else whole
    /// and full size on as many lines as it takes. `short`: "Closes at night" on one line whatever its size.
    @ViewBuilder private func nightlyLine(short: Bool) -> some View {
        let words = nightlyWords(short)
        // In steps, since text left to shrink by itself goes straight to its least.
        nightlyEdge(ViewThatFits(in: .horizontal) {
            FitsFrom(1) { words }
            FitsFrom(0.9) { words }
            FitsFrom(max(0.82, least)) { words }
            FitsFrom(max(0.75, least)) { words }
            if short { words.lineLimit(1).minimumScaleFactor(least) } else { words.fixedSize(horizontal: false, vertical: true) }
        })
    }
    /// It stops short of the trailing edge, where the longest would stand against the face's frame.
    private func nightlyEdge(_ line: some View) -> some View { line.fontWeight(.medium).padding(.trailing, 3) }
    private func nightlyWords(_ short: Bool) -> Text {
        Text("\(mark(.closesAtNight)) \(Text(short ? closingShort : AccessLine.closesAtNight.text).foregroundStyle(ink))")
    }
    private func mark(_ line: AccessLine) -> Text { Text(Image(systemName: line.symbol)).foregroundStyle(tone(line)) }
    private var empty: some View {
        Group {
            switch family {
            case .accessoryCircular: ZStack { colors.disc; Image(systemName: "moon.stars") }
            case .accessoryCorner: Image(systemName: "moon.stars").widgetLabel("Nyx")
            case .accessoryInline: Text("Nyx · choose a place")
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Label("Nyx", systemImage: "moon.stars").font(.headline)
                    // Short enough to read whole on a 40 mm face; VoiceOver hears the longer "Choose a place
                    // in Nyx on Apple Watch." (`summary`).
                    Text("Choose a place in Nyx.").font(.caption2).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(ink)
    }
    /// Set to a place no longer saved: the mark of a place taken off the map, and the two words that say why.
    private var unsaved: some View {
        Group {
            switch family {
            case .accessoryCircular: ZStack { colors.disc; Image(systemName: "mappin.slash") }
            case .accessoryCorner: Image(systemName: "mappin.slash").widgetLabel("No longer saved")
            case .accessoryInline: Text("\(Image(systemName: "mappin.slash")) \(Text("No longer saved"))")
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Label("No longer saved", systemImage: "mappin.slash").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Text("Edit the complication to choose another place.").font(.caption2).foregroundStyle(muted).lineLimit(2).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(ink)
    }
    func summary(_ night: Night) -> String {
        // The iPhone widget's words (`Night.widgetSummary`): the closure in every family, right after
        // the score it stands beside, then what the clouds rest on and smoke that holds the score down.
        var parts = [night.widgetSummary(closure: entry.closure, danger: entry.shownDanger, reasonFollows: night.cloudReason(entry.notes) != nil)]
        // In every family, though only the rectangular one has room to show them; a danger alert
        // is already in the night's own words.
        parts += entry.notes.filter(\.spokenAfterSummary).map { $0.spoken(wrist: true) }
        if let next = entry.next {
            // Closed here, not in the catalog: a time that ends in "p.m." takes no second period.
            parts.append(Sentences.end(String(localized: "watch.summary.nextAt", defaultValue: "\(next.title) at \(night.park.time(next.date))",
                                              comment: "A sentence in the watch complication's VoiceOver summary: the night's next moment and its clock time. No final period.")))
            // The time is the park's: where its clock is not this watch's, say whose.
            parts.append(night.park.spokenZone(at: next.date) ?? "")
        }
        return Sentences.join(parts)
    }
}

#Preview("Tonight • old forecast, rectangular") { OldForecastPreview() }
#Preview("Tonight • old forecast and closure") { OldForecastPreview(closure: "Keys View Road and the Geology Tour Road closed for repairs through November") }
#Preview("Tonight • old forecast • xxxLarge") { OldForecastPreview(closure: "Keys View Road closed at night").dynamicTypeSize(.xxxLarge) }
#Preview("Tonight • versions differ") { OldForecastPreview(old: false, differs: true) }
#Preview("Tonight • old forecast, Cloud forecasts off") { OldForecastPreview(forecastsOff: true) }
#Preview("Tonight • no true darkness (Denali in June)") { OldForecastPreview(old: false, park: "dena", month: 6) }
#Preview("Tonight • no true darkness, closure • xxxLarge") { OldForecastPreview(closure: "Park road closed past mile 15", old: false, park: "dena", month: 6).dynamicTypeSize(.xxxLarge) }
#Preview("Tonight • versions differ, old forecast and closure") { OldForecastPreview(closure: "Keys View Road closed at night", differs: true) }
#Preview("Tonight • danger alert") { OldForecastPreview(danger: OldForecastPreview.heat, old: false) }
#Preview("Tonight • danger alert, old forecast • xxxLarge") { OldForecastPreview(danger: OldForecastPreview.heat).dynamicTypeSize(.xxxLarge) }
#Preview("Tonight • danger alert, every family") { DangerFamiliesPreview() }
#Preview("Tonight • park closes at night, every family") { DangerFamiliesPreview(park: "whsa", danger: nil) }
#Preview("Tonight • park closes at night, closures not checked") { OldForecastPreview(old: false, unchecked: true, park: "whsa") }
#Preview("Tonight • park closes at night, closure") { OldForecastPreview(closure: "Dunes Drive closed for missile testing", old: false, park: "whsa") }
#Preview("Tonight • closures not checked") { OldForecastPreview(old: false, unchecked: true) }
#Preview("Tonight • closures not checked, German") { OldForecastPreview(old: false, unchecked: true).environment(\.locale, Locale(identifier: "de")) }
#Preview("Tonight • closure on a short card") { OldForecastPreview(closure: "Keys View Road closed at night", old: false, height: 44) }
/// The rectangular face with a forecast 36 hours old (or an iPhone on another version of Nyx), in
/// full colour and tinted, from the real engine.
private struct OldForecastPreview: View {
    /// A danger alert's words, illustrative only, as the iPhone hands one over (`WatchContext.dangers`).
    static let heat = "Extreme heat. Carry water and avoid hiking after 10 a.m."
    var closure: String? = nil
    var danger: String? = nil
    var old = true
    var differs = false
    var forecastsOff = false
    var unchecked = false
    /// Another bundled park, and a month to draw it in (Denali in June has no true darkness).
    var park: String? = nil
    var month: Int? = nil
    var height: CGFloat = 60
    private var entry: WatchSkyEntry {
        var cache: [String: SkyConditions] = [:]
        let place = park.flatMap { id in (try? ParkData.load())?.first { $0.id == id } }
        let snapshot = place.map { SavedSkySnapshot(parks: [$0], forecasts: [:]) } ?? SavedSkySnapshot.sample
        let date = month.flatMap { Calendar.current.date(from: DateComponents(year: 2026, month: $0, day: 20, hour: 22)) } ?? .now
        let entry = WatchTimeline.entry(at: date, snapshot: snapshot, look: .red, cache: &cache)
        return WatchSkyEntry(date: entry.date, night: entry.night, next: entry.next, nightVision: false, closure: closure, danger: danger, unchecked: unchecked,
                             cloudsOld: old, dataDiffers: differs, forecastsOff: forecastsOff)
    }
    var body: some View {
        VStack(spacing: 8) {
            WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry).frame(height: height)
            WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry).frame(height: height).environment(\.widgetRenderingMode, .accented)
        }
        .padding(.horizontal, 6)
    }
}
/// A danger alert, or a park that closes every night, in the circular, corner and inline families,
/// in full colour and in night vision.
private struct DangerFamiliesPreview: View {
    /// Another bundled park than the sample's.
    var park: String? = nil
    var danger: String? = OldForecastPreview.heat
    private func entry(red: Bool) -> WatchSkyEntry {
        var cache: [String: SkyConditions] = [:]
        let place = park.flatMap { id in (try? ParkData.load())?.first { $0.id == id } }
        let entry = WatchTimeline.entry(at: .now, snapshot: place.map { SavedSkySnapshot(parks: [$0], forecasts: [:]) } ?? SavedSkySnapshot.sample, look: .red, cache: &cache)
        return WatchSkyEntry(date: entry.date, night: entry.night, next: entry.next, nightVision: red, danger: danger)
    }
    var body: some View {
        VStack(spacing: 8) {
            ForEach([false, true], id: \.self) { red in
                HStack(spacing: 8) {
                    WatchComplicationView(previewFamily: .accessoryCircular, entry: entry(red: red)).frame(width: 50, height: 50)
                    WatchComplicationView(previewFamily: .accessoryCorner, entry: entry(red: red)).frame(width: 50, height: 50)
                }
                WatchComplicationView(previewFamily: .accessoryInline, entry: entry(red: red)).frame(height: 20)
            }
        }
        .padding(.horizontal, 6)
    }
}
