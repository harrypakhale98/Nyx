import ActivityKit
import AlarmKit
import Foundation

/// The Live Activity for a night in the field, shared by the app (which starts and updates it)
/// and the widget extension (which draws it). Everything is computed on the phone when it starts,
/// so it needs no push server: the night's milestones travel in the attributes, the countdown is a
/// system timer, and the line from dusk to dawn fills by itself.
nonisolated struct FieldActivityAttributes: ActivityAttributes {
    struct Milestone: Codable, Hashable, Sendable {
        let title: String
        let date: Date
        let symbol: String
    }
    struct ContentState: Codable, Hashable, Sendable {
        /// The next milestone when the app last looked; the countdown runs to it.
        var next: Milestone?
        /// Draw in red: night vision was on.
        var nightVision: Bool
        /// Set once the night is over.
        var finished: Bool=false
        /// "Heading out": a night followed ahead, before true darkness and before field mode. The
        /// face then leads with sunset, true darkness and the park's closure line. Optional, like
        /// every field added after 1.1 (7), so a state written by an earlier build still decodes.
        var heading: Bool?=nil
        /// When Nyx worked this state out; the stale face says so ("Updated 7:44 PM").
        var updated: Date?=nil
        /// The night's darkness score, band and closure line as Nyx last worked them out, so a night
        /// followed on Monday shows Friday's clouds once Nyx has seen them. Optional so a state
        /// written by build 8 still decodes; the faces then read the attributes' copies, set when the
        /// night was followed. Once `score` is set the state's closure is the whole truth: nil means
        /// the closure was lifted.
        var score: Int?=nil
        var band: String?=nil
        var closure: String?=nil
        /// The park's danger alert where no closure stands, under the closure's rules: once `score` is
        /// set, nil means none stands. Optional, so a state written before it still decodes.
        var danger: String?=nil
        /// When that score was worked out: the time of the cloud forecast it rests on.
        var scoredAt: Date?=nil
        /// The five together, read and written as one.
        var scored: Scored? {
            get { score.map { Scored(score: $0, band: band ?? "", closure: closure, danger: danger, at: scoredAt ?? updated ?? .distantPast) } }
            set { score=newValue?.score; band=newValue?.band; closure=newValue?.closure; danger=newValue?.danger; scoredAt=newValue?.at }
        }
    }
    /// A followed night's score as Nyx last worked it out (`ContentState.scored`).
    struct Scored: Hashable, Sendable {
        let score: Int
        let band: String
        let closure: String?
        /// The park's danger alert, where no closure stands.
        var danger: String?=nil
        /// When the score was worked out: the time of the cloud forecast it rests on.
        let at: Date
    }
    let parkID: String
    let parkName: String
    let score: Int
    let band: String
    /// The ends of the line: sunset and sunrise. Where the Sun does not set or rise that night (`sun`) they are only
    /// where the line starts and the night is over, and no face names them: read `sunset` and `ending`.
    let dusk: Date
    let dawn: Date
    let darkStart: Date?
    let darkEnd: Date?
    /// At most eight, earliest first, so the whole activity stays far below ActivityKit's 4 KB.
    let milestones: [Milestone]
    /// The park's IANA zone: the Lock Screen shows park time, as field mode does, wherever the
    /// phone's clock is set. Optional so an activity started by an earlier build still decodes.
    var timeZoneID: String? = nil
    var timeZone: TimeZone { timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current }
    /// The night as the park's calendar names it (`Night.id`), so each night is followed once.
    var nightID: Date?=nil
    /// The park's closure, as Nyx words it beside the score, when the night was followed.
    var closure: String?=nil
    /// The park's danger alert when the night was followed, where no closure stood. Optional, so an
    /// activity started by an earlier build still decodes.
    var danger: String?=nil
    /// True where the park closes to the public every night (`Place.closesAtNight`). Nil from an earlier build.
    var closesAtNight: Bool?=nil
    /// What the Sun does on a night, noon to noon, without a sunset or without a sunrise.
    struct Sun: Codable, Hashable, Sendable {
        let sets: Bool
        let rises: Bool
        /// The midnight sun: above the horizon all night.
        let staysUp: Bool
    }
    /// Nil where the Sun both sets and rises (nearly every night), and from an earlier build.
    var sun: Sun?=nil
    /// Sunset; nil in the polar night and under the midnight sun.
    var sunset: Date? { sun?.sets == false ? nil : dusk }
    /// Sunrise; nil in the polar night and under the midnight sun.
    var sunrise: Date? { sun?.rises == false ? nil : dawn }
    /// The last moment the faces name: sunrise, or in the polar night the dawn twilight that ends true darkness. Nil
    /// where neither comes (the midnight sun): the faces then say how the whole night is (`allNight`), with no time.
    var ending: Milestone? {
        if let sunrise { return Milestone(title: String(localized: "Sunrise"), date: sunrise, symbol: "sunrise") }
        return darkEnd.flatMap { end in milestones.last { $0.date == end && $0.symbol == "sun.horizon" } }
    }
    /// A night with no `ending`, in a title's few words and in a line: the midnight sun, or, very near a pole, a
    /// night that is dark or in twilight from noon to noon.
    var allNight: (title: String, line: String, symbol: String) {
        if sun?.staysUp == true { return (String(localized: "The Sun is up"), String(localized: "The Sun stays up all night."), "sun.max") }
        if darkStart != nil { return (String(localized: "True darkness"), String(localized: "True darkness"), "moon.stars") }
        return (String(localized: "No true darkness"), SkyConditions.noDarknessMessage(tonight: true), "sun.horizon")
    }
    /// What the faces say about getting in before arrival, in `AccessLine`'s order: that the park closes every
    /// night, then the closure or the danger alert.
    func access(_ state: ContentState) -> [AccessLine] {
        AccessLine.lines(closesAtNight: closesAtNight == true, closure: closure(state), danger: danger(state))
    }
    /// The score, band, closure and danger alert the faces show: the state's, once it carries them, else the
    /// copies made when the night was followed (a state written by build 8).
    func score(_ state: ContentState) -> Int { state.score ?? score }
    func band(_ state: ContentState) -> String { state.band ?? band }
    func closure(_ state: ContentState) -> String? { state.score != nil ? state.closure : closure }
    /// Never beside a closure: the closure takes its place, as everywhere.
    func danger(_ state: ContentState) -> String? { closure(state) == nil ? (state.score != nil ? state.danger : danger) : nil }
    /// How long a score may be old before the faces name its day: "94 · Pristine as of Wed".
    static let scoreAgeLimit: TimeInterval=18*3600
    /// The day the shown score was worked out, when that was more than 18 hours before dusk; nil
    /// when it is recent. A night followed ahead by build 8 has no score time; its plan time
    /// (`updated`, set when it was followed) stands in, which is when its score was worked out.
    func scoreDay(_ state: ContentState) -> Date? {
        guard let at=state.scoredAt ?? (state.score == nil && state.heading == true ? state.updated : nil) else { return nil }
        return dusk.timeIntervalSince(at)>Self.scoreAgeLimit ? at : nil
    }
    /// "94 · Pristine", or "94 · Pristine as of Wed" when the score is old. Park time. A score worked
    /// out in the small hours of the night's own day names its time instead ("as of 1:10 AM"), as
    /// naming the weekday would name today. The time has its own key: languages word "as of" a
    /// time and a weekday apart (Spanish "datos del vie." but "datos: 1:10 a.m.").
    /// `short`: the band's one word in place of its whole line ("Good" for "Good, early look, haze or
    /// smoke"), for a face where the whole line would be cut.
    func scoreLine(_ state: ContentState, locale: Locale = .current, short: Bool = false) -> String {
        let band=short ? ScoreBand.band(score(state)).label : band(state)
        guard let day=scoreDay(state) else { return "\(score(state)) · \(band)" }
        if sameParkDay(day) {
            return String(localized: "field.scoreLine.asOfTime", defaultValue: "\(score(state)) · \(band) as of \(day.formatted(time(locale)))",
                          comment: "Live Activity score line for a score worked out earlier the same day; the last value is a clock time (1:10 AM), not a weekday.")
        }
        return String(localized: "\(score(state)) · \(band) as of \(day.formatted(weekday(.abbreviated,locale)))")
    }
    /// What a state's face shows of its night, for deciding whether a refresh changes anything:
    /// the score line (score, band and the "as of" day in park time), the closure and the danger alert.
    func shows(_ state: ContentState) -> [String?] { [scoreLine(state), closure(state), danger(state)] }
    /// The score as VoiceOver hears it on the Lock Screen, and before arrival (`heading`) that the park
    /// closes every night, then the closure, else the danger alert, first, as everywhere ("Closure alert: Keys View Road closed at night.
    /// Darkness score 78, Excellent."): the warning glyph is silent.
    func spokenScore(_ state: ContentState, heading: Bool, locale: Locale = .current) -> String {
        Sentences.join((heading ? access(state) : []).map(\.spoken)+[spokenScore(state, locale: locale)])
    }
    /// What VoiceOver hears for the score: "Darkness score 94, Pristine, as of Wednesday.", or
    /// "…, as of 1:10 AM." on the night's own day.
    func spokenScore(_ state: ContentState, locale: Locale = .current) -> String {
        guard let day=scoreDay(state) else { return String(localized: "Darkness score \(score(state)), \(band(state)).") }
        // Closed here, not in the catalog: a time that ends in "p.m." takes no second period.
        if sameParkDay(day) {
            return Sentences.end(String(localized: "field.spokenScore.asOfTime", defaultValue: "Darkness score \(score(state)), \(band(state)), as of \(day.formatted(time(locale)))",
                                        comment: "Spoken Live Activity score for a score worked out earlier the same day; the last value is a clock time (1:10 AM), not a weekday. No final period."))
        }
        return Sentences.end(String(localized: "Darkness score \(score(state)), \(band(state)), as of \(day.formatted(weekday(.wide,locale)))"))
    }
    /// Whether a moment falls on the park's calendar day of the night's dusk.
    private func sameParkDay(_ date: Date) -> Bool {
        var calendar=Calendar(identifier: .gregorian)
        calendar.timeZone=timeZone
        return calendar.isDate(date, inSameDayAs: dusk)
    }
    private func weekday(_ width: Date.FormatStyle.Symbol.Weekday, _ locale: Locale) -> Date.FormatStyle {
        var style=Date.FormatStyle(locale: locale).weekday(width)
        style.timeZone=timeZone
        return style
    }
    /// "1:10 AM" in park time.
    private func time(_ locale: Locale) -> Date.FormatStyle {
        var style=Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone=timeZone
        return style
    }
    /// True when this activity is for that park on that night. An activity from an earlier build
    /// (no night recorded) matches the night whose sunset it starts from.
    func covers(parkID id: String, night evening: Date) -> Bool {
        guard id == parkID else { return false }
        if let nightID { return nightID == evening }
        let since=dusk.timeIntervalSince(evening)
        return since>=0 && since<24*3600
    }
    /// The one milestone every face counts down to, so title, symbol and countdown never disagree:
    /// the state's next milestone. Nil when the night is over, when only sunrise is left, and once
    /// that moment has passed with no update (stale): Nyx cannot know which moment is next while
    /// the phone sleeps, so the faces then list the night's times and name none of them next.
    func shown(_ state: ContentState, isStale: Bool) -> Milestone? {
        guard !state.finished, !isStale else { return nil }
        return state.next
    }

    /// The stale face's schedule: every milestone after the one the state was counting down to, as
    /// clock times. They stay true however long the phone sleeps; none of them is called next.
    func schedule(_ state: ContentState) -> [Milestone] {
        guard !state.finished, let next=state.next else { return [] }
        return after(next)
    }
    /// The stale face's rows: at most `limit` of the schedule's marks, then the night's `ending`, once.
    func times(_ state: ContentState, limit: Int) -> [Milestone] {
        let last=ending
        return schedule(state).filter { $0.date != last?.date }.prefix(limit)+(last.map { [$0] } ?? [])
    }
    /// The milestones after the one the state points at, for when the state has gone stale.
    func after(_ milestone: Milestone?) -> [Milestone] {
        guard let milestone else { return milestones }
        return milestones.filter { $0.date>milestone.date }
    }
    /// Where a moment falls along the night, 0 at dusk and 1 at dawn.
    func fraction(_ date: Date) -> Double {
        let span=dawn.timeIntervalSince(dusk)
        return span>0 ? min(1, max(0, date.timeIntervalSince(dusk)/span)) : 0
    }
    /// The state at `now`: the next marked milestone, or finished once the night is over. A night
    /// followed ahead stays "heading out" until true darkness begins (or sunset, without any), and
    /// counts down to that moment: a crescent Moon setting in the twilight before it would make the
    /// activity stale early, and the heading face (the closure with it) gone before arrival. Sunset
    /// is not among the marks, so a night with no true darkness counts down to it by name: the
    /// heading face then ends at sunset, as it ends at true darkness on any other night. Under the
    /// midnight sun there is no sunset either: it counts to the next mark, if any.
    func state(at now: Date, nightVision: Bool, heading: Bool=false) -> ContentState {
        let finished=now>=dawn
        let end=darkStart ?? dusk
        let ahead=heading && !finished && now<end
        let arrival=darkStart == nil ? sunset.map { Milestone(title: String(localized: "Sunset"), date: $0, symbol: "sunset") } : milestones.first { $0.date>=end }
        let next=finished ? nil : (ahead ? arrival : nil) ?? milestones.first { $0.date>now }
        return ContentState(next: next, nightVision: nightVision, finished: finished, heading: ahead ? true : nil, updated: now)
    }
    /// Stale when the countdown reaches its milestone (the view then shows the night's remaining
    /// times, not a timer); at dawn when nothing is left.
    /// `scored` carries the night's latest score, band, closure and danger alert (`ContentState.scored`).
    func content(at now: Date, nightVision: Bool, heading: Bool=false, updated: Date?=nil, scored: Scored?=nil) -> ActivityContent<ContentState> {
        var state=state(at: now, nightVision: nightVision, heading: heading)
        if let updated { state.updated=updated }
        state.scored=scored
        return ActivityContent(state: state, staleDate: state.finished ? nil : state.next?.date ?? dawn, relevanceScore: state.finished ? 0 : 50)
    }
}

/// What a field-mode alarm carries, so the alarm's own Live Activity can name the park.
nonisolated struct FieldAlarmMetadata: AlarmMetadata {
    let parkName: String
    let kind: String
}
