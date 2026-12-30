import Foundation

/// "Where should I go, and on which night, for the next good meteor shower?", one rule for every device:
/// the iPhone, its widgets, reminders and Siri, Apple Watch and Vision Pro. The words are in `ShowerPlan`.
/// Pure: the places, their nights, closures and "now" come in.
///
/// **Which shower.** The next return `WhatsUp.Events.isNotable` accepts (a published ZHR of 15 or more, the
/// calendar's own mark), when its peak is at most `reach` days off. Of two peaks less than 48 hours apart,
/// which fall in the same three nights in every time zone, the one with the higher ZHR. A shower stays the
/// answer until its peak night is over at every place, and through the night after while that still
/// qualifies somewhere.
///
/// **Which nights.** The peak night and the one either side, noon to noon in each place's own time zone (one
/// peak can fall on two dates in two zones), never before the night under way and never one whose true
/// darkness is over (its sunrise, where there is none). A night counts when its expected rate (`SkyAlmanac.showers`) is What's up's own bar for
/// a row, `WhatsUp.showerRow`, 10 an hour or more.
///
/// **The night at each place** (`choose`). The best scored of them, unless another scores at most `pointsForMeteors` lower and should show
/// more meteors: neighbouring nights often score alike while the peak brings twice as many. The other night must count
/// clouds if the best scored one does, must not be held down by smoke unless that one is, and must score the same or
/// have a higher rate as shown (`WhatsUp.rateText`), so no point is given up for a difference nobody can see. Of
/// these, the most meteors an hour times the share of clear sky, by the cloud the score counted: the rate counts the
/// Moon and sky glow but no clouds, and a peak behind cloud is no gain. That product only chooses; it is never shown.
/// Where another of these shows the same rate, scores higher and is no cloudier, it is taken instead.
/// Where it costs points, the row says so (`ShowerPlan.Row.whyThisNight`).
///
/// **The order of places.** By that one night each: `BestNightsInReach.make`, so `NightPlanner.better(_:_:closures:)`, as
/// Best nights. The Darkness Score decides, with clouds, the Moon, closures and ties as everywhere else; a park that
/// closes to the public every night comes after every open place, names no best moment and is never recommended. The
/// meteor rate never ranks one place against another. The shower reminder picks its place by the same order, among the
/// nights that earn one (`NotificationScheduler.showerPlans`).
///
/// **How sure.** A peak time is the IMO calendar's, or worked out from the Sun's longitude where only a date is
/// published, or for a year with no calendar yet. Rates are a rough guide for one observer under the
/// place's estimated sky glow. Clouds are not in them (the score has those), and a real return can differ
/// widely, most of all for a shower the table marks variable. The best moment is sampled every ten minutes,
/// with moonrise and moonset within about 15 minutes.
///
/// **The next one with somewhere to go** (`later`). Where the answer about the next shower recommends no place, the first
/// later return that does, by the same bar, nights and order: a bright Moon hides one shower, and the question was where to go. Where none is close
/// (`ShowerPlan.State.quiet`) the shower named by its date is weighed first, and where that one has somewhere to go nothing
/// more is said. Each shower's coming return only, never the same shower a year on. It is the first that passes the bar
/// and nothing better than that: the Geminids of 2027, under a full Moon, pass it. So its score and band are always said with it.
///
/// **Cost.** At most three nights a place, on the day after a peak up to four. Pass nights already worked
/// out where a surface has them (`night`); a widget works a plan out once per timeline. `later` is a call of its own, asked for only
/// where it is shown: up to three nights a place again for every return it weighs, seven at most.
nonisolated enum ShowerPlanner {
    /// How many days ahead a peak is close enough to plan for; past it the answer is the next peak's date.
    static let reach = 45
    /// How far below a place's best scored night the one chosen there may score, for more meteors. Fewer points than
    /// separate the bands from Fair up. A number of its own, not `NightPlanner.closurePenalty`, though the two are equal today.
    static let pointsForMeteors = 10
    /// A night after the peak is over 48 hours after the peak at the latest, wherever it falls in the night.
    private static let span: TimeInterval = 48*3600

    /// One coming return of a shower: its peak instant and that year's published rate.
    struct Return: Sendable, Equatable {
        let shower: SkyAlmanac.MeteorShower
        let peak: Date
        var zhr: Double { shower.zhr(in: SkyAlmanac.year(of: peak)) }
        /// The same return, in plans made at different moments: a peak worked out from the Sun lands a hair apart each time.
        func isSame(as other: Return) -> Bool { shower.code == other.shower.code && abs(peak.timeIntervalSince(other.peak)) < 86400 }
        /// "Mon, Dec 14": the peak's night in a time zone, noon to noon, for where there is no place to date it at.
        func day(in zone: TimeZone, now: Date) -> String {
            let style = Park.nightStyle(timeZone: zone)
            return ShowerPlanner.day(WhatsUp.peakNight(peak, calendar: style.calendar), style: style, now: now)
        }
    }
    /// A night as every answer about a shower dates it: "Mon, Dec 14", with its year where it is past `reach` and in another one, or
    /// over half a year off. A shower named the week after its peak is answered with next year's, which would read as the one just gone.
    static func day(_ night: Date, style: Date.FormatStyle, now: Date) -> String {
        let short = style.weekday(.abbreviated).month(.abbreviated).day(), calendar = style.calendar
        let days = night.timeIntervalSince(now)/86400
        let far = days > 183 || (days > Double(reach) && calendar.component(.year, from: night) != calendar.component(.year, from: now))
        return night.formatted(far ? short.year() : short)
    }
    /// Every notable shower's coming return, the soonest first; one just past its peak keeps its place until the
    /// night after is over. Also the choices for a question that names a shower (`only`).
    static func returns(at now: Date, table: SkyEvents = .shared, almanac: SkyAlmanac = SkyAlmanac()) -> [Return] {
        table.meteorShowers.compactMap { shower in
            guard let peak = almanac.peakDate(of: shower, near: now) else { return nil }
            return peak.addingTimeInterval(span) > now ? notable(shower, peak) : following(shower, peak, almanac)
        }.sorted(by: sooner)
    }
    /// The table's showers a person's words name, by their name in the app's language or the IMO's English one: those
    /// named whole; else those sharing the most words of it, a word begun or in the singular included ("Lyrids", "the
    /// Perseid meteor shower"; "Aquariids" is two of them); else those a few letters begin or stand in ("eta"). Empty
    /// where they name none ("next", "meteor shower"), or only what most names have ("流星群"). Notable or not: a caller
    /// that needs a return looks for one in `returns`.
    static func named(_ text: String, table: SkyEvents = .shared) -> [SkyAlmanac.MeteorShower] {
        let asked = Park.folded(text)
        guard !asked.isEmpty else { return [] }
        let names = table.meteorShowers.map { shower in (shower: shower, names: [shower.localizedName, shower.name].map(Park.folded)) }
        func those(_ matches: (String) -> Bool) -> [SkyAlmanac.MeteorShower] { names.filter { $0.names.contains(where: matches) }.map(\.shower) }
        let whole = those { asked.contains($0) }
        guard whole.isEmpty else { return whole }
        // Four letters or more: "del", "du" and "eta" are in more than showers' names.
        func words(_ text: String) -> [Substring] { text.split(separator: " ").filter { $0.count > 3 } }
        let spoken = words(asked)
        func shared(_ name: String) -> Int { words(name).filter { word in spoken.contains { word.hasPrefix($0) || $0.hasPrefix(word) } }.count }
        let most = names.flatMap(\.names).map(shared).max() ?? 0
        guard most == 0 else { return those { shared($0) == most } }
        let begun = those { $0.hasPrefix(asked) || $0.contains(" "+asked) }
        guard begun.isEmpty else { return begun }
        let within = those { $0.contains(asked) }
        return within.count*2 < names.count ? within : []
    }
    private static func notable(_ shower: SkyAlmanac.MeteorShower, _ peak: Date) -> Return? {
        WhatsUp.Events.isNotable(shower, peak: peak) ? Return(shower: shower, peak: peak) : nil
    }
    private static func following(_ shower: SkyAlmanac.MeteorShower, _ peak: Date, _ almanac: SkyAlmanac) -> Return? {
        almanac.peakDate(of: shower, near: peak.addingTimeInterval(365.25*86400)).flatMap { notable(shower, $0) }
    }
    private static func sooner(_ a: Return, _ b: Return) -> Bool { (a.peak, a.shower.code) < (b.peak, b.shower.code) }
    /// The one to answer about, of `returns` in order.
    private static func next(of ahead: [Return]) -> Return? {
        guard let first = ahead.first else { return nil }
        return ahead.prefix { $0.peak.timeIntervalSince(first.peak) < span }.reduce(first) { $1.zhr > $0.zhr ? $1 : $0 }
    }

    /// The answer for `places`, in the order to keep on a tie. `night` gives a place's night by its evening
    /// (`Park.evening`): one already worked out, else `NightPlanner.night`; it is asked only for candidate nights.
    /// `closures` and `dangers`: each park's line from its last park update, as Nyx words them. `only`: a shower's
    /// code, for a question that names one; its next return then answers however far off it is, and one
    /// just past its peak until no place has a night left with a meteor an hour. `viewing`: the place whose page asks, where it may
    /// not be among `places`; its own nights hold a named return too, and it is never ranked for it. `zone` dates the
    /// peak where there is no place to date it at. Nil only when the bundled shower table cannot be read, or
    /// `only` names no notable shower.
    static func plan(_ places: [Park], at now: Date, closures: [String: String] = [:], dangers: [String: String] = [:], only: String? = nil, viewing: Park? = nil,
                     table: SkyEvents = .shared, almanac: SkyAlmanac = SkyAlmanac(), zone: TimeZone = .current,
                     night: (Park, Date) -> Night) -> ShowerPlan? {
        let every = returns(at: now, table: table, almanac: almanac)
        var ahead = every.filter { only == nil || $0.shower.code == only }
        // Each turn either answers or moves one shower to its next year, so the loop ends within the table.
        for _ in 0...ahead.count {
            guard let coming = next(of: ahead) else { return nil }
            if only == nil, coming.peak.timeIntervalSince(now) > Double(reach)*86400 {
                return ShowerPlan(coming: coming, state: .quiet, isNext: true, rows: [], misses: [], place: places.first, peakIsOver: false, zone: zone, now: now)
            }
            let found = search(coming, places, now: now, almanac: almanac, night: night)
            // A named return that peaked last night is still what was asked about, though no place earns a row.
            func left(_ search: Search) -> Bool { !search.months.isEmpty || search.misses.contains { $0.shower.hourlyRate >= 1 } }
            var over = found.over, held = only != nil && left(found)
            if only != nil, !held, !found.peakAhead, let viewing {
                let own = search(coming, [viewing], now: now, almanac: almanac, night: night)
                held = left(own); over.formUnion(own.over)
            }
            let stands = !found.months.isEmpty || found.peakAhead
            if stands || held {
                return answer(coming, found, over: over, isNext: only == nil || (stands && next(of: every) == coming), among: places,
                              fallback: held ? viewing : nil, closures: closures, dangers: dangers, zone: zone, now: now)
            }
            ahead.removeAll { $0 == coming }
            ahead = (ahead+[following(coming.shower, coming.peak, almanac)].compactMap { $0 }).sorted(by: sooner)
        }
        return nil
    }

    /// The returns `later` weighs after `plan`, in the order it weighs them; no night is worked out. Empty where the plan sends someone
    /// somewhere, or is not about the next shower. Of two peaks less than 48 hours apart the one with the higher ZHR first, as in `plan`.
    static func laterReturns(after plan: ShowerPlan, table: SkyEvents = .shared, almanac: SkyAlmanac = SkyAlmanac()) -> [Return] {
        guard plan.isNext, plan.recommended == nil else { return [] }
        var ahead = returns(at: plan.now, table: table, almanac: almanac).filter { $0.isSame(as: plan.coming) ? plan.state == .quiet : $0.peak > plan.peak }
        var order: [Return] = []
        while let coming = next(of: ahead) {
            order.append(coming)
            ahead.removeAll { $0 == coming }
        }
        return order
    }
    /// The first later shower with somewhere to go among `places`, where `plan` has nowhere: an answer like `plan`'s own, always with a
    /// `recommended` place (this type's comment, "The next one with somewhere to go"). Give the places, closures and dangers `plan` was
    /// given. Nil where `plan` already sends someone somewhere, where the shower it names by date turns out to, where no later one
    /// does, and, before any night is asked for, where no place is open at night. `night`: as for `plan`, one shower's nights at a time.
    static func later(after plan: ShowerPlan, among places: [Park], closures: [String: String] = [:], dangers: [String: String] = [:],
                      table: SkyEvents = .shared, almanac: SkyAlmanac = SkyAlmanac(), night: (Park, Date) -> Night) -> ShowerPlan? {
        let open = places.filter { !$0.closesAtNight }
        guard !open.isEmpty else { return nil }
        for coming in laterReturns(after: plan, table: table, almanac: almanac) {
            // The one who asked has gone, or asked again from somewhere else (`PlanModel.prepareLaterShower`).
            guard !Task.isCancelled else { return nil }
            let found = search(coming, open, now: plan.now, almanac: almanac, night: night)
            guard !found.months.isEmpty else { continue }
            guard !coming.isSame(as: plan.coming) else { return nil }
            return answer(coming, found, over: found.over, isNext: false, among: open, closures: closures, dangers: dangers, zone: plan.zone, now: plan.now)
        }
        return nil
    }
    /// The answer about `coming` from what `search` found: one night a place (`choose`), the places in order. `over`: where its peak night is
    /// over. `fallback`: the place that dates the peak where `places` has none.
    private static func answer(_ coming: Return, _ found: Search, over: Set<String>, isNext: Bool, among places: [Park], fallback: Park? = nil,
                               closures: [String: String], dangers: [String: String], zone: TimeZone, now: Date) -> ShowerPlan {
        let chosen = found.months.compactMap(choose)
        let higher = Dictionary(chosen.compactMap { choice in choice.higher.map { (choice.night.park.id, $0) } }, uniquingKeysWith: { first, _ in first })
        let ranking = BestNightsInReach.make(chosen.map { [$0.night] }, closures: closures, inReach: places.count, limit: .max)
        let rows = ranking.rows.compactMap { row in
            let tonight = row.best.park.currentNight(at: now)
            return found.showers[row.id]?[row.best.id].map {
                ShowerPlan.Row(night: row.best, shower: $0, now: now, isTonight: row.best.id == tonight,
                               closure: closures[row.id], danger: dangers[row.id], lowered: ranking.loweredByClosure == row.id,
                               higher: higher[row.id], higherIsTonight: higher[row.id]?.id == tonight)
            }
        }
        let place = rows.first?.park ?? found.misses.first?.park ?? places.first ?? fallback
        return ShowerPlan(coming: coming, state: rows.isEmpty ? .nowhere : .places, isNext: isNext, rows: rows, misses: found.misses,
                          place: place, peakIsOver: place.map { over.contains($0.id) } ?? false, zone: zone, now: now)
    }

    /// Whether a night is over for a shower: as its true darkness ends, at its sunrise where there is none, else as the night itself
    /// ends. A surface that keeps an answer asks again then, before that place's night turns over at sunrise.
    static func isOver(_ sky: SkyConditions, at now: Date) -> Bool { over(sky) <= now }
    private static func over(_ sky: SkyConditions) -> Date { sky.darkEnd ?? sky.sunrise ?? sky.end }
    /// The first moment after the plan was made that a night of tonight's in it is over (`isOver`), far off where none is: from
    /// then the plan is stale. iPhone, iPad and Vision Pro ask again at it.
    static func expiry(of plan: ShowerPlan) -> Date {
        (plan.rows.map(\.night) + plan.misses.map(\.night)).filter { $0.id == $0.park.currentNight(at: plan.now) }
            .map { over($0.sky) }.filter { $0 > plan.now }.min() ?? .distantFuture
    }

    /// The night to go of one place's qualifying ones, and the best scored where that is another, higher night. The
    /// rule is in this type's comment, "The night at each place". Every other night is held against the best scored one, then the
    /// one with the most meteors against those that show its rate; the answer does not depend on the order they come in. Nil with none.
    static func choose(_ nights: [(night: Night, shower: SkyAlmanac.ShowerNight)]) -> (night: Night, higher: Night?)? {
        guard let top = nights.min(by: { NightPlanner.better($0.night, $1.night) }) else { return nil }
        let shown = WhatsUp.rateText(top.shower.hourlyRate)
        func meteors(_ choice: (night: Night, shower: SkyAlmanac.ShowerNight)) -> Double {
            Double(choice.shower.hourlyRate)*(1-min(100, max(0, choice.night.score.cloudUsed ?? 0))/100)
        }
        let candidates = nights.filter { other in
            let score = other.night.score, below = top.night.score.value-score.value
            return below <= pointsForMeteors && NightPlanner.countsCloudsFirst(top.night, other.night) == nil
                && (!score.isSmokeLimited || top.night.score.isSmokeLimited)
                && (below == 0 || (other.shower.hourlyRate > top.shower.hourlyRate && WhatsUp.rateText(other.shower.hourlyRate) != shown))
        }
        // `top` is always among them.
        let pick = candidates.min { a, b in
            let ma = meteors(a), mb = meteors(b)
            return ma != mb ? ma > mb : NightPlanner.better(a.night, b.night)
        } ?? top
        // Nor is a point given up between two that show the same rate: 24 and 23 an hour read alike.
        let same = candidates.filter {
            WhatsUp.rateText($0.shower.hourlyRate) == WhatsUp.rateText(pick.shower.hourlyRate) && $0.night.score.value > pick.night.score.value
                && ($0.night.score.cloudUsed ?? 0) <= (pick.night.score.cloudUsed ?? 0)
        }
        let chosen = same.min { NightPlanner.better($0.night, $1.night) } ?? pick
        return (chosen.night, chosen.night.score.value < top.night.score.value ? top.night : nil)
    }

    private struct Search {
        /// Each place's qualifying nights with the shower on each; places with none are in `misses`, the nearest to qualifying first.
        var months: [[(night: Night, shower: SkyAlmanac.ShowerNight)]] = [], misses: [ShowerPlan.Miss] = []
        var showers: [String: [Date: SkyAlmanac.ShowerNight]] = [:]
        /// The peak night is still to come or under way somewhere.
        var peakAhead = false
        /// The places where it is over.
        var over: Set<String> = []
    }
    private static func search(_ coming: Return, _ places: [Park], now: Date, almanac: SkyAlmanac, night: (Park, Date) -> Night) -> Search {
        var found = Search()
        // With no places, by the peak alone.
        found.peakAhead = places.isEmpty && coming.peak > now
        for park in places {
            let peakNight = WhatsUp.peakNight(coming.peak, calendar: park.calendar), tonight = park.currentNight(at: now)
            var kept: [(night: Night, shower: SkyAlmanac.ShowerNight)] = [], nearest: ShowerPlan.Miss?
            if peakNight < tonight { found.over.insert(park.id) }
            for evening in (-1...1).map({ park.date(peakNight, addingDays: $0) }) where evening >= tonight {
                let night = night(park, evening)
                if isOver(night.sky, at: now) {
                    if evening == peakNight { found.over.insert(park.id) }
                    continue
                }
                if evening == peakNight { found.peakAhead = true }
                guard let shower = almanac.showers([coming.shower], for: park, sky: night.sky, bortle: park.bortleEstimate).first else { continue }
                if shower.hourlyRate >= WhatsUp.showerRow {
                    kept.append((night, shower))
                    found.showers[park.id, default: [:]][night.id] = shower
                } else {
                    let miss = ShowerPlan.Miss(night: night, shower: shower, peakIsOver: found.over.contains(park.id))
                    nearest = nearest.map { miss.closer(than: $0) ? miss : $0 } ?? miss
                }
            }
            if !kept.isEmpty { found.months.append(kept) } else if let nearest { found.misses.append(nearest) }
        }
        found.misses = found.misses.enumerated().sorted { a, b in
            if a.element.closer(than: b.element) { return true }
            return !b.element.closer(than: a.element) && a.offset < b.offset
        }.map(\.element)
        return found
    }
}

nonisolated extension NightPlanner {
    /// `ShowerPlanner.plan` with this planner's own nights: the widgets, Siri and the watch, which keep no month of nights.
    func nextShower(among places: [Park], now: Date, closures: [String: String] = [:], dangers: [String: String] = [:], only: String? = nil,
                    table: SkyEvents = .shared) -> ShowerPlan? {
        ShowerPlanner.plan(places, at: now, closures: closures, dangers: dangers, only: only, table: table) { night($0, on: $1, now: now) }
    }
    /// `ShowerPlanner.later` with this planner's own nights: Siri, Ask Nyx, the Shower page and Vision Pro's list. Never a widget or a
    /// view's body: it can work out several showers' nights.
    func laterShower(after plan: ShowerPlan, among places: [Park], closures: [String: String] = [:], dangers: [String: String] = [:],
                     table: SkyEvents = .shared) -> ShowerPlan? {
        ShowerPlanner.later(after: plan, among: places, closures: closures, dangers: dangers, table: table) { night($0, on: $1, now: plan.now) }
    }
}

/// `ShowerPlanner`'s answer, and every sentence about it that more than one device says: the surfaces lay these
/// out and write none of their own. A shower's name leads its sentence and takes no article in English, so
/// each language keeps its own.
nonisolated struct ShowerPlan: Sendable {
    enum State: Sendable, Equatable {
        /// `rows` has somewhere to go.
        case places
        /// A shower is close, but no place asked about reaches 10 an hour on any of its nights.
        case nowhere
        /// No notable shower peaks within `ShowerPlanner.reach` days; `shower` is the next one.
        case quiet
    }
    let coming: ShowerPlanner.Return
    let state: State
    /// Whether this is the answer about whichever shower comes next, asked for by name or not: only that one has a `ShowerPlanner.later`.
    /// Asked for by name in the two days after another's peak it may be false for the next one: only that other's nights could tell.
    let isNext: Bool
    /// Every place with a qualifying night, on the one chosen there (`ShowerPlanner.choose`), the best scored first. A surface shows as many as it has
    /// room for and never sorts them again; `NightPlanner.partedAtNight` finds where "Listed last" stands.
    let rows: [Row]
    /// The places with no qualifying night, the nearest to one first.
    let misses: [Miss]
    /// The place whose time zone dates the peak: the first row's, else the nearest miss's, else the first asked about.
    let place: Park?
    /// The peak's night is over at `place`, which has the night after left.
    let peakIsOver: Bool
    let zone: TimeZone
    let now: Date

    var shower: SkyAlmanac.MeteorShower { coming.shower }
    var peak: Date { coming.peak }
    /// The place and night to go to: the first row, except where every row's park closes to the public every
    /// night (`BestNightsInReach.isRecommended`). The rows still stand then, without "best".
    var recommended: Row? { rows.first.flatMap { BestNightsInReach.isRecommended($0.night) ? $0 : nil } }
    func row(for id: String) -> Row? { rows.first { $0.id == id } }
    /// Why a place has no row; nil where it has one, or where its nights around the peak are over.
    func miss(for id: String) -> Miss? { misses.first { $0.id == id } }
    /// Whether the shower's answer is this very place and night, so the hero that shows it takes
    /// `Row.meteorLine` instead of a row of its own below.
    func isLed(by night: Night) -> Bool { recommended.map { $0.id == night.park.id && $0.night.id == night.id } ?? false }
    /// The peak's night at a place, by its evening, as a `Night.id`: for a surface that shows a shower only when
    /// its peak falls on one of the nights it lists.
    func peakNight(at park: Park) -> Date { WhatsUp.peakNight(peak, calendar: park.calendar) }

    // MARK: Words

    /// The feature's name on every device: the page, the watch's row, Siri.
    static var title: String { String(localized: "Next meteor shower", comment: "The feature's name everywhere: a page title on iPhone, a row on Apple Watch, a section on Vision Pro and Siri's card. Nyx picks the next shower worth planning for, and the place and night to watch it.") }
    /// Which places the watch, a widget and a reminder weigh.
    static var amongSaved: String { String(localized: "Among your saved places", comment: "Beside the best place for the next meteor shower on Apple Watch and in a widget: it was chosen from the places the person saved in Nyx, not from every park.") }

    /// "Geminids peak tonight", "Geminids peak on Mon, Dec 14": the shower and its peak's night at `place`, where
    /// it is dated noon to noon like every night, so a peak before dawn on the 14th reads the 13th. Once
    /// that night is over, "Geminids, the night after the peak".
    var headline: String {
        guard let place else { return Self.peaks(shower, Self.on(coming.day(in: zone, now: now))) }
        let night = peakNight(at: place)
        if peakIsOver { return Phrase.clauses([shower.localizedName, String(localized: "the night after the peak")]) }
        return Self.peaks(shower, Self.when(night, at: place, isTonight: night == place.currentNight(at: now), now: now))
    }
    /// What the shower itself is like, for beside the answer: that it runs for weeks, that its rates vary. Empty for neither.
    var notes: [String] {
        [shower.runsForWeeks ? String(localized: "Active for weeks; its strongest nights are around the peak.", comment: "About a meteor shower active for a month or more (Perseids, Orionids). Beside one night or a list of nights.") : "",
         shower.variable == true ? String(localized: "Rates vary from year to year.", comment: "About a meteor shower whose peak rate changes from one year to the next (Quadrantids, Orionids).") : ""].filter { !$0.isEmpty }
    }
    /// Why some places are not in the list, said once under it; nil when every place is.
    var leftOutNote: String? {
        rows.isEmpty || misses.isEmpty ? nil : String(localized: "Places where fewer than \(WhatsUp.showerRow) meteors an hour are expected around the peak are left out.", comment: "Under the list of places for the next meteor shower. The number is always 10.")
    }
    /// Why a place with a closure stands lower than its score, said once under the list; nil with no closure in
    /// it, or where a row says it itself (`Row.lowered`), or with one place, which ranks below nothing.
    var closureNote: String? {
        rows.count > 1 && rows.contains { $0.closure != nil } && !rows.contains(where: \.lowered) ? BestNightsInReach.closureNote : nil
    }
    /// Why the shower sends someone past `park`, which another screen puts first: it would lead here too but for its closure. Tonight
    /// shows it under its shower line. Nil where the park leads, or stands lower on its score.
    func closureReason(_ park: Park) -> String? {
        guard let first = rows.first, first.id != park.id, let own = row(for: park.id), own.closure != nil, NightPlanner.better(own.night, first.night) else { return nil }
        return String(localized: "For the shower, \(park.shortName) ranks lower because of its closure.", comment: "Tonight, under a line that sends someone to one park for a meteor shower while the score above is another park's, which has a closure in its latest park alert. The value is that other park.")
    }
    /// What it says when there is nowhere to send anyone; nil with rows. `spoken` says "meteors an hour" and a
    /// range as "from … to …".
    /// Quiet: "No notable meteor shower peaks in the next 45 days. Next: April Lyrids on Thu, Apr 22."
    /// Nowhere: "April Lyrids peak on Thu, Apr 22. At best 5–10 an hour, at Big Bend. A bright Moon hides …"
    func message(spoken: Bool = false) -> String? {
        switch state {
        case .places: return nil
        case .quiet:
            let day = Self.on(place.map { ShowerPlanner.day(peakNight(at: $0), style: $0.nightStyle(), now: now) } ?? coming.day(in: zone, now: now))
            // A date may end in its own full stop ("Do., 22. Apr."), where the sentence needs no second.
            return Sentences.oneStop(String(localized: "No notable meteor shower peaks in the next \(ShowerPlanner.reach) days. Next: \(shower.localizedName) \(day).", comment: "The number is always 45. Then the next notable shower and its night: \"April Lyrids on Thu, Apr 22\". Notable is Nyx's word for a shower strong enough to plan a trip around; weaker ones may peak sooner."))
        case .nowhere:
            return Sentences.join([Sentences.end(headline), nearest(spoken: spoken) ?? ""])
        }
    }
    /// The nearest place to an answer and why it is none, beside `headline`, which has already said where the peak is over.
    func nearest(spoken: Bool = false) -> String? { misses.first?.sentence(spoken: spoken, peakSaid: peakIsOver) }
    /// Siri's answer: one place and one night, or `message`. With no screen in view, two sentences: "Geminids peak
    /// tonight: from 60 to 130 meteors an hour at Big Bend. Darkness score 91, Excellent, early look." Else the best
    /// moment, what the clouds rest on and `notes` too. How a park is reached by boat or plane is never dropped. The
    /// caller puts the park's closing, closure or danger alert first (`ClosureLine.around`).
    /// `clouds`: the caller's own line on a night with a full forecast (Apple Watch says when the iPhone sent it).
    func answer(voiceOnly: Bool, forecastsOn: Bool = true, device: TimeZone = .current, clouds: String? = nil) -> String {
        guard let row = rows.first else { return message(spoken: true) ?? "" }
        var parts = [Sentences.end(row.spokenSentence), row.scoreSentence(withBasis: voiceOnly)]
        if !voiceOnly { parts += [row.bestMoment(device: device) ?? "", clouds ?? row.night.cloudSentence(forecastsOn: forecastsOn), row.night.smokeSentence(tonight: row.isTonight) ?? ""]+notes }
        return Sentences.join(parts+[row.park.boatOrPlaneNote ?? ""])
    }
    /// Of a plan from `ShowerPlanner.later`, what it adds to the answer that had nowhere to go: "Perseids on Thu, Aug 12 are the next to
    /// go out for: 40–90 an hour at Big Bend." Not in `message`, which screens without a later plan read too. Never called good:
    /// it is only the first with somewhere to go, so a surface always gives the score and band with it (`laterAnswer`). `spoken`: the rate in words.
    func laterSentence(spoken: Bool = false) -> String? {
        guard let row = recommended else { return nil }
        return Sentences.end(String(localized: "\(row.shower.shower.localizedName) \(row.when) are the next to go out for: \(spoken ? row.spokenRate : row.rate) at \(row.park.shortName)", comment: "After an answer that no place is worth the drive for the next meteor shower: the first later shower that has one. The shower, \"on\" and a date, the meteors an hour, the park: \"Perseids on Thu, Aug 12 are the next to go out for: 40–90 an hour at Big Bend\". Not a promise of a good night: its darkness score and band follow."))
    }
    /// `laterSentence`, its score and band with what the clouds rest on, then how the park is reached by boat or plane: "… Darkness score 47,
    /// Fair, usual clouds." What stands about getting in comes after it, never before: it is not the first answer's.
    func laterAnswer(spoken: Bool = true) -> String? {
        guard let row = recommended, let lead = laterSentence(spoken: spoken) else { return nil }
        return Sentences.join([lead, row.scoreSentence(withBasis: true), row.park.boatOrPlaneNote ?? ""])
    }

    fileprivate static func peaks(_ shower: SkyAlmanac.MeteorShower, _ when: String) -> String {
        String(localized: "\(shower.localizedName) peak \(when)", comment: "A meteor shower and the night of its peak: \"Geminids peak tonight\", \"Geminids peak on Mon, Dec 14\". The second part is \"tonight\" or \"on\" and a date.")
    }
    fileprivate static func when(_ night: Date, at park: Park, isTonight: Bool, now: Date) -> String {
        isTonight ? String(localized: "tonight") : on(ShowerPlanner.day(night, style: park.nightStyle(), now: now))
    }
    private static func on(_ day: String) -> String { String(localized: "on \(day)") }
}

// MARK: One place

nonisolated extension ShowerPlan {
    /// One place, on the night to be there for the shower: its best scored one, or one near it that should bring more meteors.
    struct Row: Sendable, Identifiable {
        /// The night with its score, as everywhere else: `NightPlanner.night`'s.
        let night: Night
        /// The shower that night there: the rate, the radiant's height, the best moment. For the moment a
        /// surface may name or mark, read `best`, which a park that closes every night does not have.
        let shower: SkyAlmanac.ShowerNight
        /// When the plan was made, which decides whether its dates need a year (`ShowerPlanner.day`).
        let now: Date
        let isTonight: Bool
        let closure: String?
        let danger: String?
        /// The one row that says why its closure stands it below a lower score (`BestNightsInReach.closureNote`).
        let lowered: Bool
        /// The best scored night here, where this one scores lower and was chosen for its meteors (`ShowerPlanner.choose`); else nil.
        let higher: Night?
        let higherIsTonight: Bool
        var id: String { night.park.id }
        var park: Park { night.park }
        /// The moment to be there; nil at a park that closes to the public every night.
        var best: Date? { park.closesAtNight ? nil : shower.best }
        /// "60–130 an hour", in What's up's words. Plain text beside a score, never set as one.
        var rate: String { WhatsUp.rateText(shower.hourlyRate) }
        /// "from 60 to 130 meteors an hour", for VoiceOver and Siri: a number never follows the score bare.
        var spokenRate: String { ShowerPlan.spokenRate(shower.hourlyRate) }
        /// "60–130 meteors an hour": the rate on a line of its own under a score, away from the shower's name.
        var rateInFull: String {
            let (low, high) = WhatsUp.rateRange(shower.hourlyRate)
            return low < high ? String(localized: "\(low)–\(high) meteors an hour", comment: "A meteor shower's expected rate on a line of its own under a darkness score. Elsewhere it is \"60–130 an hour\".") : rate
        }
        /// "Darkness score 91, Excellent.", or with what the clouds rest on: "Darkness score 91, Excellent, usual clouds."
        func scoreSentence(withBasis: Bool) -> String { String(localized: "Darkness score \(night.score.value), \(withBasis ? night.score.bandWithBasis : night.score.band.label).") }
        /// "tonight", "on Mon, Dec 14".
        var when: String { ShowerPlan.when(night.id, at: park, isTonight: isTonight, now: now) }
        /// "Best around 2:10 a.m., Moon down.", then "Times in Mountain Time." where a clock time is said and the
        /// place's clock is not this device's. `clock`: how a surface writes the time where it says the zone itself
        /// (`Park.zonedTime`), so no note follows. Nil where there is no moment to name (`best`).
        func bestMoment(device: TimeZone = .current, clock: ((Date) -> String)? = nil) -> String? {
            guard let best, let line = WhatsUp.bestMoment(shower, sky: night.sky, park: park, clock: clock) else { return nil }
            return Sentences.join([line, clock == nil && !WhatsUp.beforeDawn(best, sky: night.sky) ? ZoneNote.sentence(park, at: best, device: device) : ""])
        }
        /// "Sun, Dec 13 scores higher, but fewer meteors are expected.": why the one answer is not the place's best
        /// scored night, which other pages name. Nil where it is, or scores the same. For the Shower page's first place, `spoken`
        /// where the row is the one answer, and Ask Nyx's record; Siri, Apple Watch and the widgets leave it out for room.
        var whyThisNight: String? {
            guard let higher else { return nil }
            if higherIsTonight { return String(localized: "Tonight scores higher, but fewer meteors are expected.", comment: "Under the later night Nyx picks for a meteor shower: tonight has a little higher darkness score at the same place.") }
            return String(localized: "\(ShowerPlanner.day(higher.id, style: park.nightStyle(), now: now)) scores higher, but fewer meteors are expected.", comment: "Under the night Nyx picks for a meteor shower, where another night at the same place has a little higher darkness score. The value is that other night's date: \"Sun, Dec 13 scores higher, but fewer meteors are expected.\"")
        }
        /// "Geminids peak on Sun, Dec 13: 60–130 an hour at Big Bend"; on a night beside the peak, chosen where the peak's own
        /// scores too far below it or is cloudier, "Geminids on Mon, Dec 14: …", since the peak is not that night's. Tonight's capsule, the widget,
        /// the calendar's peek.
        var sentence: String { sentence(rate: rate) }
        /// `sentence` for the ear, the rate said in words ("from 60 to 130 meteors an hour"), so no number follows the date
        /// bare: Siri's answer and the large widget's spoken summary.
        var spokenSentence: String { sentence(rate: spokenRate) }
        fileprivate func sentence(rate: String) -> String {
            let name = shower.shower.localizedName
            return shower.isPeakNight ? String(localized: "\(name) peak \(when): \(rate) at \(park.shortName)")
                : String(localized: "\(name) \(when): \(rate) at \(park.shortName)", comment: "A meteor shower on a night beside its peak: the shower, \"tonight\" or \"on\" and a date, the meteors an hour, the park. \"Geminids on Sun, Dec 13: 60–130 an hour at Big Bend\".")
        }
        /// "Geminids on Mon, Dec 14 at Big Bend": `sentence` where it does not fit. The rate goes first; the place and the night never do.
        var shortSentence: String {
            String(localized: "\(shower.shower.localizedName) \(when) at \(park.shortName)", comment: "Short form for a widget: a meteor shower, \"tonight\" or \"on\" and a date, and the park. \"Geminids on Mon, Dec 14 at Big Bend\".")
        }
        /// "Big Bend, 91" on the peak's own night, else with its night: "Big Bend, 91 on Sun, Dec 13". Set after
        /// `ShowerPlan.headline` and before `rate` in a compact row.
        var placeAndScore: String {
            shower.isPeakNight ? String(localized: "\(park.shortName), \(night.score.value)")
                : String(localized: "\(park.shortName), \(night.score.value) \(when)", comment: "A park, its darkness score, and \"tonight\" or \"on\" and a date: \"Big Bend, 91 on Sun, Dec 13\".")
        }
        /// "Geminids, peak tonight: 60–130 an hour", as What's up says it: the one line a hero that already
        /// shows this place, night and score takes.
        var meteorLine: String { meteorLine(rate: rate) }
        /// `meteorLine` for the ear, the rate said in words.
        var spokenMeteorLine: String { meteorLine(rate: spokenRate) }
        private func meteorLine(rate: String) -> String {
            String(localized: "\(Phrase.clauses([shower.shower.localizedName, WhatsUp.peakNote(shower, park: park, sky: night.sky, isTonight: isTonight)])): \(rate)")
        }
        /// Whether the night also meets the stricter bar of Tonight's capsule and the shower reminder:
        /// a major shower's peak night, 20 an hour or more, the Moon down (`WhatsUp.Events.earnsReminder`).
        var earnsReminder: Bool { WhatsUp.Events.earnsReminder(shower) }
        /// What stands beside the score about getting in. In a ranked list the danger alert stays out, as in
        /// every such list; where the row is the one answer, it is in.
        func access(inList: Bool, unchecked: String? = nil) -> [AccessLine] {
            AccessLine.lines(park, closure: closure, danger: inList ? nil : danger, unchecked: unchecked)
        }
        /// What VoiceOver says for the row on every device: the place and night, "Darkness score 91, Excellent.", the
        /// rate with "meteors an hour", the best moment, why not a higher night where the row is the one answer (`whyThisNight`),
        /// what the clouds rest on where that is less than a full forecast, smoke, then `access`, why it stands lower, and how to get there where a car does not simply drive in.
        func spoken(inList: Bool, unchecked: String? = nil, device: TimeZone = .current) -> String {
            // One stop: a day name can end in one ("Mo. 14. Dez.").
            let lead = Sentences.oneStop(String(localized: "\(Phrase.clauses([park.shortName, isTonight ? when : ShowerPlanner.day(night.id, style: park.nightStyle(), now: now)])). Darkness score \(night.score.value), \(night.score.band.label)."))
            var parts = [lead, Phrase.opened(spokenRate), bestMoment(device: device) ?? "", inList ? "" : whyThisNight ?? ""]+night.standaloneBasisLabels
            parts += access(inList: inList, unchecked: unchecked).map(\.spoken)
            if lowered { parts.append(BestNightsInReach.closureNote) }
            if let note = park.accessNote { parts.append(String(localized: "Getting there: \(note)")) }
            return Phrase.sentences(parts)
        }
    }

    /// A place none of whose nights reaches 10 an hour: its best night, and why.
    struct Miss: Sendable, Identifiable {
        let night: Night
        let shower: SkyAlmanac.ShowerNight
        /// The peak's night is over here, and only the night after was left to weigh.
        let peakIsOver: Bool
        var id: String { night.park.id }
        var park: Park { night.park }
        /// Whether this is nearer to an answer than `other`: a park that closes every night never is beside one that
        /// does not, then the higher rate, then one with a moment at all, then the peak's own night.
        func closer(than other: Miss) -> Bool {
            if park.closesAtNight != other.park.closesAtNight { return other.park.closesAtNight }
            if shower.hourlyRate != other.shower.hourlyRate { return shower.hourlyRate > other.shower.hourlyRate }
            if (shower.best == nil) != (other.shower.best == nil) { return shower.best != nil }
            return shower.isPeakNight && !other.shower.isPeakNight
        }
        enum Reason: Sendable, Equatable { case noDarkness, moonlight, radiantLow, offPeak, past, skyGlow, weak }
        /// What keeps the meteors away: whatever costs the most of them at the night's best moment, by the rate's own
        /// terms (`SkyAlmanac.showers`), where it costs half or more; else the return is simply a weak one here.
        var reason: Reason {
            guard night.sky.darkHours > 0 else { return .noDarkness }
            guard shower.best != nil else { return .radiantLow }
            let faintness = shower.shower.faintness
            let costs: [(reason: Reason, factor: Double)] = [
                (.moonlight, shower.moonDownAtBest ? 1 : pow(faintness, SkyAlmanac.moonMagnitudes(night.sky.moon))),
                (.radiantLow, 1/max(0.01, sin(shower.radiantAltitude*SkyAlmanac.rad))),
                (peakIsOver ? .past : .offPeak, 1/max(0.01, shower.activity)),
                (.skyGlow, pow(faintness, SkyAlmanac.glowMagnitudes(bortle: park.bortleEstimate)))]
            guard let worst = costs.max(by: { $0.factor < $1.factor }), worst.factor >= 2 else { return .weak }
            return worst.reason
        }
        /// The reason as a sentence, in What's up's words where it has them. "Here" is this place.
        var reasonSentence: String {
            switch reason {
            case .noDarkness: String(localized: "Without true darkness at this latitude, few meteors will show.")
            case .moonlight: String(localized: "A bright Moon hides all but the brightest meteors.")
            case .radiantLow: String(localized: "The radiant, the point the meteors seem to come from, is low here while the sky is darkest, so few meteors show.", comment: "Why a park is no place for the next meteor shower.")
            // The peak itself: in daylight or twilight here, or with the radiant low.
            case .offPeak: WhatsUp.poorReason(shower, park: park, sky: night.sky)
            case .past: String(localized: "The peak is over.", comment: "Why a park is no place for a meteor shower any more: the night of its peak has passed, and the night after brings too few.")
            case .skyGlow: String(localized: "Sky glow here hides more than half of the meteors.", comment: "Why a park near a city is no place for the next meteor shower. Sky glow: the artificial light in the sky.")
            case .weak: String(localized: "A weak return from this park; a rough guide.")
            }
        }
        /// "At best 5–10 an hour, at Big Bend. A bright Moon hides all but the brightest meteors." The figure is left
        /// out where there is no moment to expect any.
        func sentence(spoken: Bool = false, peakSaid: Bool = false) -> String {
            let rate = spoken ? ShowerPlan.spokenRate(shower.hourlyRate) : WhatsUp.rateText(shower.hourlyRate)
            return Sentences.join([shower.best == nil ? "" : String(localized: "At best \(rate), at \(park.shortName).", comment: "The most meteors an hour any of the places can expect, and the place: \"At best 5–10 an hour, at Big Bend.\""), peakSaid && reason == .past && shower.best != nil ? "" : reasonSentence])
        }
    }

    /// A rate for the ear: "from 60 to 130 meteors an hour"; `WhatsUp.rateText` where there is no range to say.
    static func spokenRate(_ rate: Int) -> String { WhatsUp.spokenRate(rate) }
}

nonisolated extension SkyAlmanac.MeteorShower {
    /// Active for a month or more by its published window (Eta Aquariids, Southern Delta Aquariids, Perseids, Orionids).
    var runsForWeeks: Bool {
        func day(_ text: String) -> Int? {
            let parts = text.split(separator: "-").compactMap { Int($0) }, before = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
            return parts.count == 2 && (1...12).contains(parts[0]) ? before[parts[0]-1]+parts[1] : nil
        }
        guard let first = day(start), let last = day(end) else { return false }
        return (last-first+365)%365+1 >= 30
    }
}
