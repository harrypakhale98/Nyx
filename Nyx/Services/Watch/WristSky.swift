import CoreLocation
import Foundation

/// The watch's pure logic, kept beside `WatchContext` so the watch targets compile it and the
/// iPhone's test suite checks it: which colours the wrist wears, the dark-adaptation clock, the
/// next dark moment, the Moon right now, and how old the clouds are. Nothing here draws or networks.

/// The wearer's night vision, in the iPhone's words and order: Off, On, At dusk, and the wrist's own
/// Match iPhone. At dusk is the default: Nyx's standard colours by day, red from civil dusk to civil
/// dawn at the place the iPhone's At dusk follows (its starting point, `WatchContext.duskPlace`), so
/// wrist and phone turn at the same minute; before an iPhone has sent one, at the park Tonight follows.
/// The cases keep their stored names, so a choice made before a rename survives it.
nonisolated enum PaletteChoice: String, CaseIterable, Identifiable, Sendable {
    case standard, red, automatic, phone
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: String(localized: "At dusk")
        case .red: String(localized: "On")
        case .standard: String(localized: "Off")
        case .phone: String(localized: "Match iPhone")
        }
    }
    /// Whether the wrist wears red. `phone` is the iPhone's night-vision switch, nil before the
    /// first sync (red then: at a dark site that is the safe default). At dusk reads the Sun at the
    /// iPhone's starting point (`dusk`, `WatchContext.duskPlace`) when one was sent, else at `park`
    /// (read only then); with neither it reads the watch's clock, red from 6 PM to 7 AM. Where no
    /// dusk or dawn comes within a day at the starting point, the iPhone keeps its switch as set
    /// (`NightVisionSchedule.plan`), and so does the wrist.
    func nightVision(phone: Bool?, park: @autoclosure () -> Park?, dusk: Park? = nil, at now: Date, calendar: Calendar = .current) -> Bool {
        switch self {
        case .red: return true
        case .standard: return false
        case .phone: return phone ?? true
        case .automatic:
            if let dusk {
                if let phone, WristSky.isPolar(at: dusk, now) { return phone }
                return WristSky.isCivilNight(at: dusk, now)
            }
            if let park = park() { return WristSky.isCivilNight(at: park, now) }
            let hour = calendar.component(.hour, from: now)
            return hour >= 18 || hour < 7
        }
    }
}

nonisolated enum WristSky {
    /// A place that stands only for the Sun's position (night vision at dusk): the Sun alone decides,
    /// so the time zone and sky glow play no part.
    static func place(latitude: Double, longitude: Double) -> Park {
        Park(id: "dusk", nps: nil, name: "", countryCode: "", region: "", kind: .custom, curated: false,
             latitude: latitude, longitude: longitude, timeZoneID: "UTC", darkSkyDesignated: false,
             bortleEstimate: 4, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
    }
    /// Civil night: the Sun more than 6° below the horizon. Under the midnight sun it never comes;
    /// in polar night it lasts all day.
    static func isCivilNight(at park: Park, _ date: Date) -> Bool {
        AstronomyEngine().solarAltitude(at: date, park: park) < -6
    }
    /// How far ahead At dusk looks for a dusk or dawn, on iPhone (`NightVisionSchedule.horizon`) and wrist.
    static let dayAhead: TimeInterval = 86_400
    /// No dusk or dawn within a day: the midnight Sun or polar night. Below 60° the Sun crosses −6°
    /// every day (staying above it all night needs a latitude over 90° − 23.4° − 6°, staying below it
    /// all day one over 72.6°), so only higher latitudes are searched.
    static func isPolar(at park: Park, _ date: Date) -> Bool {
        abs(park.latitude) > 60 && paletteChanges(at: park, from: date, to: date.addingTimeInterval(dayAhead)).isEmpty
    }
    /// When Automatic changes colour between `from` and `to` (the Sun crossing −6°), to the
    /// minute: complication timelines add an entry at each so the face turns red on time.
    static func paletteChanges(at park: Park, from: Date, to: Date) -> [Date] {
        let engine = AstronomyEngine()
        func value(_ date: Date) -> Double { engine.solarAltitude(at: date, park: park) + 6 }
        var changes: [Date] = []
        var a = from, va = value(from)
        while a < to {
            let b = min(to, a.addingTimeInterval(600)), vb = value(b)
            if (va < 0) != (vb < 0) {
                var lo = a, hi = b
                for _ in 0..<10 {
                    let mid = lo.addingTimeInterval(hi.timeIntervalSince(lo)/2)
                    if (value(mid) < 0) == (va < 0) { lo = mid } else { hi = mid }
                }
                changes.append(hi)
            }
            a = b; va = vb
        }
        return changes
    }
}

/// Dark adaptation on the wrist: a 30-minute clock from the moment the wearer starts it, with
/// reminders at 25 and 30 minutes. Eyes take 20 to 30 minutes; 30 is the honest end of that range.
nonisolated struct AdaptationClock: Equatable, Sendable {
    static let minutes = 30
    static let reminderMinutes = [25, 30]
    /// A clock left running is forgotten on the next visit after this long: that night is over.
    static let forgetAfter: TimeInterval = 3*3600
    let start: Date
    func elapsed(at now: Date) -> TimeInterval { max(0, now.timeIntervalSince(start)) }
    /// Whole minutes, rounded down: "12" means twelve full minutes in the dark.
    func elapsedMinutes(at now: Date) -> Int { min(Self.minutes, Int(elapsed(at: now)/60)) }
    func progress(at now: Date) -> Double { min(1, elapsed(at: now)/Double(Self.minutes*60)) }
    func isAdapted(at now: Date) -> Bool { elapsed(at: now) >= Double(Self.minutes*60) }
    /// Too old to resume, or started in the future (the clock was changed).
    func isStale(at now: Date) -> Bool { now.timeIntervalSince(start) >= Self.forgetAfter || start.timeIntervalSince(now) > 60 }
    /// How many of the reminders' minutes the clock has reached: what the open screen taps for
    /// when the reminders cannot (`reminderMinutes`).
    func remindersReached(at now: Date) -> Int { Self.reminderMinutes.filter { elapsed(at: now) >= Double($0*60) }.count }
    /// The reminders still ahead of `now`, as minutes and moments.
    func reminders(after now: Date) -> [(minutes: Int, date: Date)] {
        Self.reminderMinutes.map { ($0, start.addingTimeInterval(Double($0*60))) }.filter { $0.date > now }
    }
}

/// The next stretch of truly dark sky: the Sun 18° down and the Moon out of the way (below the
/// horizon, or too thin to matter, `AstronomyEngine.moonHidden`, as the iPhone judges it). What the
/// "Next dark" complication counts down to.
nonisolated enum DarkMoment: Equatable, Sendable {
    /// Moon-free true darkness now, until the Moon rises (`moonrise`) or dawn twilight begins.
    case darkNow(until: Date, moonrise: Bool)
    /// The next moon-free true darkness begins: when true darkness begins, or when the Moon sets.
    case begins(Date, moonset: Bool)
    /// True darkness tonight, with the Moon up through all of it.
    case moonlit(from: Date, to: Date)
    /// No true darkness tonight or tomorrow night at this latitude.
    case none

    /// `sky` supplies a night's conditions (evening in, sky out), so timelines can reuse them.
    static func next(at park: Park, now: Date, sky conditions: ((Date) -> SkyConditions)? = nil) -> DarkMoment {
        let engine = AstronomyEngine()
        let tonight = park.currentNight(at: now)
        for offset in 0..<2 {
            let evening = park.date(tonight, addingDays: offset)
            let sky = conditions?(evening) ?? engine.conditions(for: park, on: evening)
            guard let darkStart = sky.darkStart, let darkEnd = sky.darkEnd, darkEnd > darkStart, darkEnd > now else { continue }
            // Split true darkness at the Moon's crossings and keep the stretches it is out of the way.
            // A Moon too thin to matter never splits it: all of true darkness is one dark stretch.
            let crossings = sky.moon.negligible ? [] : [sky.moonrise, sky.moonset].compactMap { $0 }
            let edges = [darkStart] + crossings.filter { $0 > darkStart && $0 < darkEnd }.sorted() + [darkEnd]
            let free = zip(edges, edges.dropFirst()).filter { a, b in
                engine.moonHidden(at: a.addingTimeInterval(b.timeIntervalSince(a)/2), park: park, phase: sky.moon)
            }
            // The Moon up through all of tonight's darkness is tonight's answer; a moon-free stretch
            // already over leaves only moonlight tonight, so the answer is tomorrow night's.
            if free.isEmpty { return .moonlit(from: darkStart, to: darkEnd) }
            guard let stretch = free.first(where: { $0.1 > now }) else { continue }
            if stretch.0 <= now { return .darkNow(until: stretch.1, moonrise: stretch.1 < darkEnd) }
            return .begins(stretch.0, moonset: stretch.0 > darkStart)
        }
        return .none
    }
    /// The moment the countdown runs to at `now`, if any: the start of the dark, or its end once begun.
    func target(at now: Date) -> Date? {
        switch self {
        case .darkNow(let until, _): until
        case .begins(let date, _): date
        case .moonlit(let from, let to): from > now ? from : to
        case .none: nil
        }
    }
}

/// The Moon right now from a park: phase, how much is lit, whether it is up, and its next rise or
/// set. No forecast is involved, so it is never stale.
nonisolated struct MoonNow: Sendable {
    struct Event: Sendable, Equatable {
        let rises: Bool
        let date: Date
    }
    let phase: MoonPhase
    /// Nil without a park: the phase is the same everywhere, rising and setting are not.
    let isUp: Bool?
    let next: Event?

    /// Rises and sets from the night before the park's current one through the night after, in
    /// order. Nights run noon to noon, and in the morning "tonight" is the coming evening, so a
    /// moonset before noon belongs to the night before.
    static func events(at park: Park, around now: Date, sky conditions: ((Date) -> SkyConditions)? = nil) -> [Event] {
        let engine = AstronomyEngine()
        let tonight = park.currentNight(at: now)
        return (-1..<2).flatMap { offset -> [Event] in
            let evening = park.date(tonight, addingDays: offset)
            let sky = conditions?(evening) ?? engine.conditions(for: park, on: evening)
            return [sky.moonrise.map { Event(rises: true, date: $0) }, sky.moonset.map { Event(rises: false, date: $0) }].compactMap { $0 }
        }
        .sorted { $0.date < $1.date }
    }
    /// `night`: the phase is the park's night's (`AstronomyEngine.moonPhase(night:park:)`), the figure
    /// the Tonight widget and the app show for it, while up or down and the next rise or set stay
    /// live. Otherwise, and without a park, the phase right now.
    init(at now: Date, park: Park?, events: [Event]? = nil, night: Date? = nil) {
        let engine = AstronomyEngine()
        phase = park.flatMap { park in night.map { engine.moonPhase(night: $0, park: park) } } ?? engine.moonPhase(at: now)
        guard let park else { isUp = nil; next = nil; return }
        isUp = engine.lunarAltitude(at: now, park: park) + 0.833 > 0
        next = (events ?? Self.events(at: park, around: now)).first { $0.date > now }
    }
}

/// A place's clock times on a device that may keep another clock: one rule for the watch's faces,
/// the iPhone's Moon widget and the field Live Activity. Times stay the place's own; where its clock
/// reads differently from this device's, a time carries the place's short zone ("4:52 AM MST"),
/// since one glance cannot hold "Times in Mountain Standard Time", and VoiceOver hears whose time it is.
extension TimeZone {
    /// Whether this zone's clock reads differently from `device`'s at `date`.
    nonisolated func keepsOtherTime(at date: Date, device: TimeZone = .current) -> Bool { secondsFromGMT(for: date) != device.secondsFromGMT(for: date) }
    /// "4:52 AM" in this zone; "4:52 AM MST" with `zoned`.
    nonisolated func clockTime(_ date: Date, zoned: Bool, locale: Locale = .autoupdatingCurrent) -> String {
        var format = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        if zoned { format = format.timeZone(.specificName(.short)) }
        format.timeZone = self
        return date.formatted(format)
    }
    /// The zone's short name at `date` alone: "MST", or "GMT-7" where the language has no letters for it.
    nonisolated func shortName(at date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        var format = Date.FormatStyle(locale: locale).timeZone(.specificName(.short))
        format.timeZone = self
        return date.formatted(format)
    }
    /// "Times in Mountain Time." where this zone's clock is not `device`'s at `date`, for what VoiceOver hears.
    nonisolated func spokenZone(at date: Date, device: TimeZone = .current) -> String? { keepsOtherTime(at: date, device: device) ? timesNote : nil }
    /// "Times in Mountain Time."
    nonisolated var timesNote: String {
        let name = localizedName(for: .generic, locale: .current) ?? identifier
        return String(localized: "\(String(localized: "Times in \(name)")).")
    }
}
extension Park {
    /// Whether the park's clock reads differently from this device's at `date`: its times are park-local.
    nonisolated func keepsOtherTime(at date: Date) -> Bool { timeZone.keepsOtherTime(at: date) }
    /// A park-local time, with the park's short zone where its clock is not this device's ("4:52 AM MST").
    nonisolated func zonedTime(_ date: Date, device: TimeZone = .current) -> String { timeZone.clockTime(date, zoned: timeZone.keepsOtherTime(at: date, device: device)) }
    /// "Times in Mountain Time." where the park's clock is not this device's, for what VoiceOver hears.
    nonisolated func spokenZone(at date: Date) -> String? { timeZone.spokenZone(at: date) }
}

/// The Moon in words, one builder for the iPhone's Moon widget and the watch's Moon complication:
/// the phase, how much is lit in the reader's own percent style ("42 %" where that is the custom),
/// whether it is up, and the next moonrise or moonset in the park's time, with the park's name
/// where it fits. No event without a park, or where the Moon neither rises nor sets in the next
/// two days (far north).
nonisolated struct MoonRectangleText: Equatable, Sendable {
    let phase: String
    /// "23% lit"
    let lit: String
    /// "23% lit · up now", or `lit` alone before a park is chosen.
    let litNow: String
    /// "Rises 8:12 PM · Joshua Tree"
    let event: String?
    /// "Rises 8:12 PM"
    let shortEvent: String?
    /// "8:12 PM" alone, beside `eventSymbol`: for a face where even the short line would be cut.
    let eventTime: String?
    var eventSymbol: String { rises == false ? "moonset" : "moonrise" }
    /// The event's time carries the park's zone (`device`'s clock is another): a face short of room
    /// drops the park's name before it cuts the zone.
    let zoned: Bool
    /// For VoiceOver: "Waxing crescent, 23 percent lit. The Moon is up. Moonset at 11:40 PM, Joshua Tree.",
    /// then "Times in Pacific Time." where the park's clock is not the device's (`device`).
    let spoken: String
    private let percent: String
    private let rises: Bool?
    /// `device`: the clock of the device showing the words. Where the park's clock reads differently
    /// at the event, its time carries the park's short zone ("Rises 8:12 PM PDT", `TimeZone.clockTime`)
    /// and VoiceOver hears the park's time, then whose time it is. Nil writes the park's time alone.
    init(moon: MoonNow, park: Park?, locale: Locale = .current, device: TimeZone? = nil) {
        phase=moon.phase.name
        percent=moon.phase.percentLit.formatted(.percent.locale(locale))
        lit=String(localized: "\(percent) lit")
        switch moon.isUp {
        case true?: litNow=String(localized: "\(percent) lit · up now")
        case false?: litNow=String(localized: "\(percent) lit · down now")
        case nil: litNow=lit
        }
        var spoken=Sentences.end(moon.phase.spoken)
        if let up=moon.isUp { spoken+=" "+(up ? String(localized: "The Moon is up.") : String(localized: "The Moon is down.")) }
        guard let park, let next=moon.next else { event=nil; shortEvent=nil; eventTime=nil; rises=nil; zoned=false; self.spoken=spoken; return }
        let zoned=device.map { park.timeZone.keepsOtherTime(at: next.date, device: $0) } ?? false
        self.zoned=zoned
        let clock=zoned ? park.timeZone.clockTime(next.date, zoned: true, locale: locale) : park.time(next.date)
        rises=next.rises
        eventTime=clock
        event=next.rises ? String(localized: "Rises \(clock) · \(park.shortName)") : String(localized: "Sets \(clock) · \(park.shortName)")
        shortEvent=next.rises ? String(localized: "Rises \(clock)") : String(localized: "Sets \(clock)")
        let at=park.time(next.date)
        let zone=device.flatMap { park.timeZone.spokenZone(at: next.date, device: $0) }.map { " "+$0 } ?? ""
        self.spoken=spoken+" "+(next.rises ? String(localized: "Moonrise at \(at), \(park.shortName).") : String(localized: "Moonset at \(at), \(park.shortName)."))+zone
    }
    /// One short line for a face with room for little else: "23% · rises 11:40 PM" at `time`, or
    /// how much is lit alone without a next rise or set.
    func glance(time: String) -> String {
        switch rises {
        case true?: String(localized: "\(percent) · rises \(time)")
        case false?: String(localized: "\(percent) · sets \(time)")
        case nil: lit
        }
    }
}

/// Where the clouds in a watch score came from, and how old they are. The watch never fetches;
/// it can only say honestly what the iPhone last sent.
nonisolated enum CloudSource: Equatable, Sendable {
    /// The iPhone has never sent anything.
    case unsynced
    /// A forecast fetched at this moment, still in use.
    case fresh(Date)
    /// The iPhone's last forecast for this park is old: still scored (eased toward usual clouds, or as it
    /// stands where the place has none, until ten days out), but worth refreshing.
    case expired(Date)
    /// The iPhone sent a context without a forecast for this park; `followed` says whether it
    /// is one the iPhone sends clouds for (saved, the starting park, Tonight's answer on the
    /// iPhone, or one the watch asked for).
    case missing(followed: Bool)
    /// The iPhone follows this park but its clouds, smoke and summit layers did not fit what
    /// WatchConnectivity carries (`WatchContext.droppedParkIDs`): asking again would not help.
    case dropped
    /// A place this watch wants clouds for (kept on Tonight, or set on a face) that the iPhone's last
    /// context does not follow yet: asking tells it.
    case wanted
    /// A saved spot with no recent forecast while "Clouds at your saved spots" is off on the iPhone
    /// (`WatchContext.spotForecastsOff`): asking would not help.
    case spotsOff
    /// No recent forecast while "Cloud forecasts" is off on the iPhone (`WatchContext.forecastsOff`):
    /// it fetches no clouds at all, so asking would not help.
    case forecastsOff

    /// After this the watch asks for a fresh forecast; the score itself fades an old one by lead time.
    static let lifetime = Forecast.recentFor

    /// `wanted`: the places this watch asks the iPhone for (`WatchSky.wantedPlaces`).
    static func of(context: WatchContext?, park: Park, now: Date, wanted: [String] = []) -> CloudSource {
        guard let context else { return .unsynced }
        let spotsOff = context.spotCloudsOff(park)
        guard let updated = issued(park, forecast: context.forecasts[park.id]?.updated, layers: context.details[park.id]?.layers?.updated) else {
            // The iPhone fetches no clouds at all: said first, since nothing else would bring them.
            if context.forecastsOff { return .forecastsOff }
            // Left out for room: nothing of the place's forecast came, and asking again would not help.
            if context.droppedParkIDs.contains(park.id) { return .dropped }
            if spotsOff { return .spotsOff }
            let followed = context.followedParkIDs.contains(park.id)
            return !followed && wanted.contains(park.id) ? .wanted : .missing(followed: followed)
        }
        if now.timeIntervalSince(updated) < lifetime { return .fresh(updated) }
        if context.forecastsOff { return .forecastsOff }
        return spotsOff ? .spotsOff : .expired(updated)
    }
    /// When the clouds a park's score counts were issued. A summit above the inversion counts its mid
    /// and high layers, never its total cloud (`NightPlanner.night`): without layers it has no cloud
    /// forecast, so the line never says "Clouds from…" over a score the caption calls unavailable.
    static func issued(_ park: Park, forecast: Date?, layers: Date?) -> Date? { park.aboveInversion == true ? layers : forecast }
    /// Whether a face says "No recent forecast" where the watch app's line does: the clouds the score
    /// counts are `lifetime` old, or a forecast came without them (a summit's total cloud, no layers).
    static func faceOld(_ park: Park, forecast: Date?, layers: Date?, at date: Date) -> Bool {
        guard let updated = issued(park, forecast: forecast, layers: layers) else { return forecast != nil }
        return date.timeIntervalSince(updated) >= lifetime
    }
    /// The source's own line (`line(for:)`) already says why the clouds are not a fresh forecast, so
    /// a basis note beside it can be its short label: every case but a fresh forecast and no sync yet.
    var explainsItself: Bool {
        switch self {
        case .fresh, .unsynced: false
        case .expired, .missing, .dropped, .wanted, .spotsOff, .forecastsOff: true
        }
    }
    /// The forecast can no longer be used and the iPhone could fix that (`AskIPhoneRow` offers to ask).
    var isStale: Bool {
        switch self {
        case .expired, .missing(followed: true), .wanted: true
        default: false
        }
    }
    /// One short line for the watch, or nil when another line already says it (before any sync).
    /// `device`: the watch's clock.
    func line(for park: Park, device: TimeZone = .current) -> String? {
        switch self {
        case .unsynced: return nil
        case .fresh(let updated):
            // The park's clock, as every wrist time, with its zone where that is not this watch's ("Sat 2:09 AM CST").
            var format = Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute()
            if park.timeZone.keepsOtherTime(at: updated, device: device) { format = format.timeZone(.specificName(.short)) }
            format.timeZone = park.timeZone
            return String(localized: "Clouds from \(updated.formatted(format))")
        case .expired, .missing(followed: true): return String(localized: "No recent forecast. Open Nyx on iPhone to refresh.")
        case .missing(followed: false): return String(localized: "Save this place on iPhone for its clouds.")
        // Drops can come from Tonight's pick or the watch's own places, not only saved ones.
        case .dropped: return String(localized: "Too many places to send all their forecasts.")
        case .wanted: return String(localized: "Open Nyx on iPhone for clouds.")
        case .spotsOff: return String(localized: "Clouds at your saved spots is off in Nyx on iPhone.")
        case .forecastsOff: return FaceNote.forecastsOff.spoken(wrist: true)
        }
    }
}

/// What a face says beneath the score, one list in one order for the iPhone's widgets and the
/// watch's complications, access before the sky, since a face may have room for only the first: a danger
/// alert where no closure stands (`AlertRanking.danger`: a closure has its own line, first); that a
/// national park's closures are not known (park alerts off, or no park update covering it), so no closure
/// never reads as "nothing closed" (never beside a danger alert, which came from such an update); the iPhone running a Nyx whose data differs from this
/// watch's (`WatchContext.dataDiffers`: the same night may score differently on each; never on the iPhone's
/// own widgets); then an old forecast, or, while "Cloud forecasts" is off, the switch named instead of a
/// request to refresh (`forecastsOff`), as the watch app's line does (`CloudSource.forecastsOff`). A saved
/// spot's old forecast while "Clouds at your saved spots" is off asks for nothing (`oldSpotForecast`):
/// opening Nyx would fetch none.
/// A few words where a face has room (`short`, with no full stop, as every short line on a face),
/// whole sentences in every face's VoiceOver label (`spoken`). A danger alert is said in the night's own
/// words (`Night.widgetSummary`), so `spoken` is not said again for it. No true darkness is not a note: it is
/// why the score is low, so it stands with the score (`Night.faceBand`) and never competes with these.
nonisolated enum FaceNote: Sendable, Hashable {
    case danger(String), unchecked, versionsDiffer, oldForecast, oldSpotForecast, forecastsOff
    /// `spotCloudsOff`: the place is a saved spot whose own clouds switch is off (`SavedSkySnapshot.spotCloudsOff`,
    /// `WatchContext.spotCloudsOff`).
    static func notes(cloudsOld: Bool, dataDiffers: Bool, forecastsOff: Bool = false, spotCloudsOff: Bool = false, danger: String? = nil, unchecked: Bool = false) -> [FaceNote] {
        var notes: [FaceNote] = []
        if let danger { notes.append(.danger(danger)) }
        // A danger alert came from a park update, so the park's alerts were read.
        if unchecked && danger == nil { notes.append(.unchecked) }
        if dataDiffers { notes.append(.versionsDiffer) }
        if cloudsOld { notes.append(forecastsOff ? .forecastsOff : spotCloudsOff ? .oldSpotForecast : .oldForecast) }
        return notes
    }
    /// The danger alert's headline, where a face draws it (`DangerLine`).
    var danger: String? { if case .danger(let text) = self { text } else { nil } }
    var short: String {
        switch self {
        case .danger(let text): DangerLine.shown(text)
        case .unchecked: String(localized: "Closures not checked")
        case .versionsDiffer: String(localized: "Nyx versions differ")
        case .oldForecast, .oldSpotForecast: String(localized: "No recent forecast")
        case .forecastsOff: String(localized: "Cloud forecasts off")
        }
    }
    /// The note as a sentence. `wrist`: on Apple Watch, whose forecast and switches are the iPhone's,
    /// so it names the iPhone; on the iPhone's own widgets, the app and Your privacy.
    func spoken(wrist: Bool) -> String {
        switch self {
        case .danger(let text): DangerLine.spoken(text)
        case .unchecked: String(localized: "Closures not checked.")
        case .versionsDiffer: WatchContext.versionsNote
        case .oldForecast: wrist ? String(localized: "No recent forecast. Open Nyx on iPhone to refresh.")
            : Sentences.join([Sentences.end(short), String(localized: "Open Nyx to refresh.")])
        case .oldSpotForecast: Sentences.end(short)
        case .forecastsOff: wrist ? String(localized: "Cloud forecasts are off in Nyx on iPhone.") : String(localized: "Cloud forecasts are off in Your privacy.")
        }
    }
    /// Said in a face's VoiceOver summary after the night's own words; a danger alert is already in them.
    var spokenAfterSummary: Bool {
        switch self {
        case .danger: false
        default: true
        }
    }
    var symbol: String {
        switch self {
        case .danger: DangerLine.symbol
        case .unchecked: "questionmark.circle"
        case .versionsDiffer: "exclamationmark.arrow.triangle.2.circlepath"
        case .oldForecast, .oldSpotForecast: "clock.arrow.circlepath"
        case .forecastsOff: "icloud.slash"
        }
    }
}
/// What a face says with its score, the same on the iPhone's widgets and the watch's complications: the
/// band and what it rests on, or, on a night without true darkness (Denali in June), that in the basis's
/// place, since it is why the score is low and the clouds are not.
extension Night {
    nonisolated private var noDarknessShort: String? { sky.darkHours == 0 ? String(localized: "No true darkness") : nil }
    /// Beside the numeral: "Good, usual clouds", "Poor, no true darkness".
    nonisolated var faceBand: String {
        guard let reason = noDarknessShort else { return bandWithBasis }
        // Inside the phrase it takes a small letter, as the other bases do.
        return String(localized: "\(score.band.label), \(reason.prefix(1).lowercased()+reason.dropFirst())")
    }
    /// The same where that is too long: "Estimate", "No true darkness".
    nonisolated var faceShortBand: String { noDarknessShort ?? compactBandLabel }
    /// `faceBasisNote` in a word or two, under a band word that is already drawn: "No true darkness", the smoke that
    /// holds the score down, else "Early look" or "Estimate". Nil on a full forecast in clear air, where
    /// `faceShortBand` is the band's own word and would say it twice.
    nonisolated var faceShortBasis: String? { noDarknessShort ?? smokeLabel ?? (basis == .forecast ? nil : compactBandLabel) }
    /// Under a band word that stands alone: "Cloud forecast unavailable", "No true darkness"; nil on a full forecast.
    nonisolated var faceBasisNote: String? { noDarknessShort ?? basisNote }
    /// The note among a face's that says why this night has no cloud forecast ("Cloud forecasts off", "No recent
    /// forecast"): said instead of "Cloud forecast unavailable", never after it. Nil on a night the forecast
    /// reaches or is not due yet.
    nonisolated func cloudReason(_ notes: [FaceNote]) -> FaceNote? {
        guard basis == .usual, !beyondForecast else { return nil }
        return notes.first { [.oldForecast, .oldSpotForecast, .forecastsOff].contains($0) }
    }
    /// `faceBasisNote` beside a face's notes: the reason takes its place, with any smoke, and the notes left for
    /// lines of their own go on without it. "Moon and darkness only" and "No true darkness" keep theirs.
    nonisolated func faceBasis(_ notes: [FaceNote]) -> (line: String?, notes: [FaceNote]) {
        guard noDarknessShort == nil, score.cloudPoints != nil, let reason = cloudReason(notes) else { return (faceBasisNote, notes) }
        return (smokeLabel.map { String(localized: "\(reason.short), \($0)") } ?? reason.short, notes.filter { $0 != reason })
    }
}
extension NightGate {
    /// "Closes at night": `line` without its subject, drawn only under the park's own name and only where the whole
    /// line does not fit. Never where no name stands (the inline faces) or where it is spoken.
    nonisolated static var shortLine: String {
        String(localized: "Closes at night", comment: "Short form of 'Park closes at night', drawn only under the park's own name where the full line does not fit. The park closes to the public every night; this is not an alert or a closure.")
    }
}

extension AccessLine {
    /// The mark where a face has room for nothing else (the opening of the score's ring, on the watch and the Lock
    /// Screen): the one place it is chosen. Alone, the nightly closing's lock would read as a locked device, so the
    /// plain "no entry" circle stands for it there. VoiceOver says the sentence. Wherever words fit, `symbol` stands with them.
    nonisolated var ringSymbol: String { self == .closesAtNight ? "nosign" : symbol }
}
/// Being at a park, for the Smart Stack on the iPhone and the watch alike: within 25 km of where people
/// stand at night there (`Park.forecastPoint`: the first named viewing spot, else the visitor centre,
/// else the park's own point, which at Denali and Kenai Fjords is wilderness far from any visitor).
nonisolated enum AtPark {
    static let radius: CLLocationDistance = 25_000
    static func region(_ park: Park) -> CLCircularRegion {
        let point = park.forecastPoint
        return CLCircularRegion(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude), radius: radius, identifier: "nyx-\(park.id)")
    }
}
