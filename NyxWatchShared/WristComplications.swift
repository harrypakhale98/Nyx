import SwiftUI
import WidgetKit

// Two more ways to tell darkness at a glance: the Moon right now (no forecast, never stale) and
// the next stretch of truly dark sky. Both follow the park Tonight follows and the wearer's colours.

/// The Moon from the followed park at one moment.
nonisolated struct MoonEntry: TimelineEntry, Sendable {
    let date: Date
    let park: Park?
    let moon: MoonNow
    let nightVision: Bool
}

/// The next truly dark sky at the followed park at one moment.
nonisolated struct NextDarkEntry: TimelineEntry, Sendable {
    let date: Date
    let park: Park?
    let moment: DarkMoment
    let nightVision: Bool
    /// The night of a moonlit moment (`DarkMoment.moonlit`), so the face says the Moon during true
    /// darkness by the iPhone's rule (`SkyConditions.moonShort`, `moonSentence`).
    var sky: SkyConditions? = nil
}

nonisolated enum WristTimeline {
    /// The followed park at `date`: the darkest of the snapshot's parks tonight, as on Tonight.
    /// `scored`: each park's night, scored once per timeline (`WatchTimeline.best`).
    static func park(at date: Date, snapshot: SavedSkySnapshot?, cache: inout [String: SkyConditions], scored: inout [String: Night]) -> Park? {
        WatchTimeline.best(at: date, snapshot: snapshot, cache: &cache, scored: &scored)?.park ?? snapshot?.parks.first
    }
    /// Now, every hour for a day, at each rise and set at every park the face may follow, whenever
    /// the followed park may change, and where Automatic changes colour. The park is picked again at
    /// each entry, as Tonight's is (`WatchTimeline.followMoments`), so the faces never mix parks.
    static func moonEntries(from now: Date, snapshot: SavedSkySnapshot?, look: WristLook) -> [MoonEntry] {
        var cache: [String: SkyConditions] = [:], scored: [String: Night] = [:]
        var moments = WatchTimeline.followMoments(from: now, snapshot: snapshot)
        for park in snapshot?.parks ?? [] {
            let list = MoonNow.events(at: park, around: now) { WatchTimeline.sky(park, evening: $0, cache: &cache) }
            moments.formUnion(list.map(\.date).filter { $0 > now && $0 < now.addingTimeInterval(86400) })
        }
        moments.formUnion(WatchTimeline.paletteMoments(from: now, snapshot: snapshot, look: look))
        return ([now] + moments.sorted()).map { date in
            let followed = park(at: date, snapshot: snapshot, cache: &cache, scored: &scored)
            // The night's lit fraction, as the iPhone's Moon widget and Tonight give it; it turns over at
            // the park's sunrise (`followMoments`). Up or down and the next rise or set stay live, found among the
            // nights around this entry, not the timeline's start: one built before dawn ends a night later than it
            // began. As the iPhone's Moon widget does; the nights themselves are shared (`cache`).
            let events = followed.map { park in MoonNow.events(at: park, around: date) { WatchTimeline.sky(park, evening: $0, cache: &cache) } }
            let moon = MoonNow(at: date, park: followed, events: events, night: followed.map { $0.currentNight(at: date) })
            return MoonEntry(date: date, park: followed, moon: moon, nightVision: look.nightVision(park: followed, at: date))
        }
    }
    /// Now, at each moment the answer changes at any park the face may follow (true darkness,
    /// moonrise, moonset, dawn) over the next day, whenever the followed park may change, hourly, and
    /// where Automatic changes colour. The park is picked again at each entry, as for the Moon.
    static func nextDarkEntries(from now: Date, snapshot: SavedSkySnapshot?, look: WristLook) -> [NextDarkEntry] {
        var cache: [String: SkyConditions] = [:], scored: [String: Night] = [:]
        let parks = snapshot?.parks ?? []
        guard !parks.isEmpty else {
            return [NextDarkEntry(date: now, park: nil, moment: .none, nightVision: look.nightVision(park: nil, at: now))]
        }
        var moments = WatchTimeline.followMoments(from: now, snapshot: snapshot)
        for park in parks {
            for offset in 0..<2 {
                let sky = WatchTimeline.sky(park, evening: park.date(park.currentNight(at: now), addingDays: offset), cache: &cache)
                for date in [sky.darkStart, sky.darkEnd, sky.moonrise, sky.moonset].compactMap({ $0 }) where date > now && date < now.addingTimeInterval(86400) {
                    moments.insert(date.addingTimeInterval(1))
                }
            }
        }
        moments.formUnion(WatchTimeline.paletteMoments(from: now, snapshot: snapshot, look: look))
        return ([now] + moments.sorted()).map { date in
            let followed = park(at: date, snapshot: snapshot, cache: &cache, scored: &scored)
            let moment = followed.map { park in DarkMoment.next(at: park, now: date) { WatchTimeline.sky(park, evening: $0, cache: &cache) } } ?? .none
            var sky: SkyConditions?
            if case .moonlit(let from, _) = moment, let park = followed { sky = WatchTimeline.sky(park, evening: park.currentNight(at: from), cache: &cache) }
            return NextDarkEntry(date: date, park: followed, moment: moment, nightVision: look.nightVision(park: followed, at: date), sky: sky)
        }
    }
}

struct MoonComplicationView: View {
    @Environment(\.widgetFamily) private var systemFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    var previewFamily: WidgetFamily?
    let entry: MoonEntry
    private var family: WidgetFamily { previewFamily ?? systemFamily }
    private var colors: WristInk { WristInk(nightVision: entry.nightVision, mode: renderingMode, contrast: contrast) }
    private var glyph: MoonGlyph { MoonGlyph(phase: entry.moon.phase, southern: (entry.park?.latitude ?? 0) < 0) }
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    colors.disc
                    VStack(spacing: 0) {
                        glyph.font(.title3).widgetAccentable()
                        Text(verbatim: Percent.text(entry.moon.phase.percentLit)).font(.system(.caption2, design: .serif).weight(.medium)).foregroundStyle(colors.muted)
                    }
                }
            case .accessoryCorner:
                glyph.font(.title2).foregroundStyle(colors.ink).widgetAccentable()
                    .widgetLabel { Text(line(zoned: false)) }
            case .accessoryInline:
                // Lit and the next rise or set; short of room, the rise or set alone, then how much is lit.
                // The park's zone stays with its time (never cut to "11:00 P…").
                let mark = Image(systemName: entry.moon.phase.symbolName(southern: (entry.park?.latitude ?? 0) < 0))
                ViewThatFits(in: .horizontal) {
                    Text("\(mark) \(line(zoned: true))")
                    if let short = text.shortEvent { Text("\(mark) \(short)") }
                    Text("\(mark) \(text.lit)")
                }
            default:
                HStack(spacing: 8) {
                    glyph.font(.title).foregroundStyle(colors.ink).widgetAccentable()
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.moon.phase.name).font(.system(.headline, design: .serif)).lineLimit(1).minimumScaleFactor(0.7)
                        // Short of room, "up now" goes whole rather than cut ("72 % beleuchtet · jetzt…").
                        ViewThatFits(in: .horizontal) {
                            FitsFrom(0.8) { Text(text.litNow) }
                            FitsFrom(0.8) { Text(text.lit) }
                        }.font(.caption2).foregroundStyle(colors.muted)
                        // The park's name goes before the time is shrunk or cut ("Sets 11:00 PM CST · Bi…"),
                        // then the word gives way to its mark, as on the Tonight card.
                        if let event = text.event {
                            ViewThatFits(in: .horizontal) {
                                Text(event).lineLimit(1)
                                if let short = text.shortEvent { FitsFrom(0.8) { Text(short) } }
                                if let time = text.eventTime { Text("\(Image(systemName: text.eventSymbol)) \(time)").lineLimit(1).minimumScaleFactor(0.8) }
                            }
                            .font(.caption2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(colors.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityIgnoresInvertColors()
        .containerBackground(for: .widget) { Color.black }
        // A tap opens tonight at the park whose Moon this is.
        .widgetURL(entry.park.flatMap { WatchLink(park: $0, evening: $0.currentNight(at: entry.date)).url })
    }
    /// The iPhone Moon widget's words (`MoonRectangleText`): "34% lit · up now", then "Sets 11:40 PM ·
    /// Joshua Tree" in park time, with the park's zone where its clock is not this watch's, and
    /// VoiceOver told whose time it is.
    private var text: MoonRectangleText { MoonRectangleText(moon: entry.moon, park: entry.park, device: .current) }
    /// "34% · rises 11:40 PM" in park time. `zoned`: with the park's zone where its clock is not this
    /// watch's (the inline line has room for it; the corner's short curve does not).
    private func line(zoned: Bool) -> String {
        guard let park = entry.park, let next = entry.moon.next else { return text.lit }
        return text.glance(time: zoned ? park.zonedTime(next.date) : park.time(next.date))
    }
    /// The iPhone widget's summary, with whose time it is where the park's clock is not this watch's.
    private var summary: String { text.spoken }
}

struct NextDarkComplicationView: View {
    @Environment(\.widgetFamily) private var systemFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    var previewFamily: WidgetFamily?
    let entry: NextDarkEntry
    /// A fixed moment for countdowns, for views built in the app (the DEBUG review); nil in the widget, which counts down live.
    var now: Date? = nil
    private var family: WidgetFamily { previewFamily ?? systemFamily }
    private var colors: WristInk { WristInk(nightVision: entry.nightVision, mode: renderingMode, contrast: contrast) }
    private var target: Date? { entry.moment.target(at: entry.date) }
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    colors.disc
                    VStack(spacing: 0) {
                        Image(systemName: symbol).font(.caption).widgetAccentable()
                        // The clock time, not a countdown: it fits the circle and never goes stale.
                        if let target, let park = entry.park {
                            Text(Self.shortTime(target, in: park))
                                .font(.system(.footnote, design: .serif).weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        } else {
                            Text(verbatim: "—").font(.footnote)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            case .accessoryCorner:
                Image(systemName: symbol).font(.title3).foregroundStyle(colors.ink).widgetAccentable()
                    .widgetLabel { headline }
            case .accessoryInline:
                // Short of room, the mark stands for the words before the park's time is cut.
                ViewThatFits(in: .horizontal) {
                    Text(inline)
                    if let target, let park = entry.park { Text("\(Image(systemName: symbol)) \(park.zonedTime(target))") }
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: symbol).font(.caption2).foregroundStyle(colors.muted)
                        WristParkName(park: entry.park).font(.system(.headline, design: .serif))
                    }
                    // The countdown whole, never cut: smaller steps ViewThatFits can measure (a shrink it
                    // cannot), then two lines in place of the clock-time line. "Mond untergegangen in
                    // 1 Std., 10 Min." lost its minutes on every case size at 70%.
                    ViewThatFits(in: .horizontal) {
                        lines(headlineSize: .body)
                        lines(headlineSize: .footnote)
                        lines(headlineSize: .caption)
                        headline.font(.system(.caption, design: .serif)).foregroundStyle(headlineInk).widgetAccentable()
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(colors.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .containerBackground(for: .widget) { Color.black }
        // A tap opens the night the countdown points into.
        .widgetURL(entry.park.flatMap { WatchLink(park: $0, evening: $0.currentNight(at: target ?? entry.date)).url })
    }
    /// "7:48", park time, without AM/PM: the circle has room for the digits only.
    static func shortTime(_ date: Date, in park: Park) -> String {
        var format = Date.FormatStyle.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()
        format.timeZone = park.timeZone
        return date.formatted(format)
    }
    private var symbol: String {
        // No park yet: the empty Tonight complication's mark, never a claim about a sky nobody chose.
        guard entry.park != nil else { return "moon.stars" }
        return switch entry.moment {
        case .darkNow: "moon.stars.fill"
        case .begins(_, true): "moonset"
        case .begins: "moon.stars"
        case .moonlit: "moon.haze"
        // The Sun stays too high all night: its own mark, since the Sun on the horizon is dawn (`NightMilestone.symbol`).
        case .none: "sun.max"
        }
    }
    /// A self-updating relative time, "in 1 hr, 10 min".
    private func reference(_ date: Date) -> Text {
        now.map { Text(verbatim: inDuration(until: date, from: $0)) } ?? Text(.currentDate, format: .reference(to: date, allowedFields: [.hour, .minute]))
    }
    /// The headline on one line at `headlineSize`, and the clock-time line under it.
    private func lines(headlineSize: Font.TextStyle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            headline.font(.system(headlineSize, design: .serif)).foregroundStyle(headlineInk).widgetAccentable().lineLimit(1)
            // No place yet, "Choose a place" says it: where would be cut on a 40 mm face, and VoiceOver hears it (`summary`).
            // Zero ideal width: only the headline decides which step fits; the clock time shrinks to its row.
            if entry.park != nil {
                Text(detail).font(.caption2).foregroundStyle(colors.muted).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    /// Amber for a live countdown only; what is so now ("Truly dark now"), "No true darkness" and "Choose a place" are starlight.
    private var headlineInk: Color {
        guard entry.park != nil else { return colors.ink }
        return switch entry.moment {
        case .begins: colors.accent
        case .moonlit(let from, _) where from > entry.date: colors.accent
        case .moonlit, .darkNow, .none: colors.ink
        }
    }
    @ViewBuilder private var headline: some View {
        if entry.park == nil {
            Text("Choose a place")
        } else {
            switch entry.moment {
            case .darkNow: Text("Truly dark now")
            case .begins(let date, true): Text("Moon down \(reference(date))")
            case .begins(let date, false): Text("Dark \(reference(date))")
            // Never "Dark in …" for a night the Moon lights all through: that is the Moon-free countdown above.
            case .moonlit(let from, _) where from > entry.date: Text("Moonlit \(reference(from))")
            // The Moon through true darkness at a glance, in the iPhone's words.
            case .moonlit: Text(entry.park.flatMap { park in entry.sky.map { $0.moonShort(park: park) } } ?? String(localized: "Dark, Moon up"))
            case .none: Text("No true darkness")
            }
        }
    }
    private var detail: String {
        // Not shown without a place (the headline says "Choose a place").
        guard let park = entry.park else { return "" }
        switch entry.moment {
        case .darkNow(let until, true): return String(localized: "Until moonrise at \(park.zonedTime(until))")
        case .darkNow(let until, false): return String(localized: "Until dawn twilight at \(park.zonedTime(until))")
        case .begins(let date, true): return String(localized: "Moonset at \(park.zonedTime(date))")
        case .begins(let date, false): return String(localized: "At \(park.zonedTime(date))")
        // The iPhone's sentence for the Moon in true darkness; how much is lit is the Moon complication's.
        case .moonlit: return entry.sky?.moonSentence(park: park, withLit: false) ?? Sentences.end(String(localized: "Moon up all through true darkness"))
        case .none: return String(localized: "The Sun stays too high at this latitude.")
        }
    }
    /// Clock times, never a countdown: inline text cannot update itself. Park time, with the park's
    /// zone where its clock is not this watch's.
    private var inline: String {
        guard let park = entry.park else { return String(localized: "Nyx · choose a place") }
        switch entry.moment {
        case .darkNow(let until, true): return String(localized: "Moon-free until \(park.zonedTime(until))")
        case .darkNow(let until, false): return String(localized: "Dark until \(park.zonedTime(until))")
        case .begins(let date, true): return String(localized: "Moon down at \(park.zonedTime(date))")
        case .begins(let date, false): return String(localized: "Dark at \(park.zonedTime(date))")
        case .moonlit(_, let to): return String(localized: "Moonlit until \(park.zonedTime(to))")
        case .none: return String(localized: "No true darkness")
        }
    }
    private var summary: String {
        guard let park = entry.park else { return String(localized: "Nyx. Choose a place in Nyx on Apple Watch.") }
        // The times are the park's: where its clock is not this watch's, say whose.
        let zone = entry.moment.target(at: entry.date).flatMap { park.spokenZone(at: $0) }
        return Sentences.join([spoken(park), zone ?? ""])
    }
    func spoken(_ park: Park) -> String {
        switch entry.moment {
        // A sentence that ends in a time is closed here, not in the catalog: "p.m." takes no second period.
        case .darkNow(let until, _): return Sentences.end(String(localized: "\(park.shortName). Truly dark now, until \(park.time(until))"))
        // Spanish ends its first sentence with the time, so "2:14 a.m." there would take a second period.
        case .begins(let date, true): return Sentences.oneStop(String(localized: "\(park.shortName). The Moon sets at \(park.time(date)); truly dark from then."))
        case .begins(let date, false): return Sentences.end(String(localized: "\(park.shortName). True darkness at \(park.time(date))"))
        case .moonlit(let from, let to): return String(localized: "\(park.shortName). True darkness from \(park.time(from)) to \(park.time(to)), with the Moon up all through it.")
        case .none: return String(localized: "\(park.shortName). No true darkness tonight at this latitude.")
        }
    }
}
