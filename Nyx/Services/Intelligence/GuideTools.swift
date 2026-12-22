import Foundation
import FoundationModels
import Synchronization

/// One record: the words the model reads (`text`, in the person's language) and, kept beside them
/// as data, what Nyx's own row shows of it: the place, the night, the score and its band, a "parks
/// near" record's distance, and the row's line for a record about something else that night. A
/// record of another shape (a starting point, no match) is its words alone. The row never reads
/// these back out of the words, which differ in every language.
nonisolated struct GuideFact: Sendable, Equatable {
    var text: String
    var place: Park?=nil
    var night: Date?=nil
    var score: Int?=nil
    var band: String?=nil
    /// What the row of a scored night cannot work out itself: a "parks near" record's distance ("220 miles
    /// straight-line from Denver, CO"), a shower record's meteors, best moment and why not a higher night.
    var detail: String?=nil
    /// The row's line where it is not the words themselves (a sky event: "Milky Way core rises at 9:40 PM").
    var line: String?=nil
}

/// What Ask Nyx's tools can look up: already-computed nights, sky events and nearby parks, from
/// the engine and the cached forecasts. The model chooses what to ask for; it never computes a
/// score, a moonrise or a distance itself, and every answer it gives cites these records' IDs.
nonisolated struct NightLookup: Sendable {
    let parks: [Park]
    let forecasts: [String: Forecast]
    let now: Date
    var table: SkyEvents = .shared
    var details: [String: ForecastDetail] = [:]
    /// Cities and towns a question may start from (`places.json`).
    var places: [StartingPlace] = StartingPlaces.all
    /// The places beyond the curated parks that a question may name: the saved spots and the world
    /// catalogue (national parks abroad and certified dark-sky places). Empty until the catalogue is read.
    var others: [Park] = []
    /// Places with a closure in the last park update: their lines carry Nyx's fixed closure flag
    /// (`OnDeviceGuide.closureRecord`), never the Park Service's words.
    var closed: Set<String> = []
    /// Places with a danger alert and no closure: the same, with Nyx's fixed safety flag (`OnDeviceGuide.dangerRecord`).
    var endangered: Set<String> = []
    /// Where "tonight" is judged from: the app's `today`, so Ask Nyx's tonight is the Tonight tab's even
    /// in the minutes after sunrise before it moves on. `now` stays the clock a forecast's age is read by.
    var today: Date?
    /// The places in reach of the person's starting point (`PlanModel.guideReach`), for a question about a shower that names
    /// no place. Nil until they are known: the national parks answer then, and the record says so.
    var reach: PlacesInReach?
    /// NOAA's aurora forecast as the app holds it, so Ask Nyx's What's up names aurora as the park page does.
    var aurora: AuroraOutlook?
    /// The bundled light map, for the nearest dark sky when what is in reach is bright (`DarkerSky`).
    var grid: SkyGrid = .shared
    /// Where a dark area may lie: the bundled land, 5 km inland (`DarkerSky.offer`).
    var onLand: @Sendable (Double, Double) -> Bool = { WorldLand.bundled?.inland(latitude: $0, longitude: $1) ?? false }
    private var tonightClock: Date { today ?? now }
    private var planner: NightPlanner { NightPlanner(forecasts: forecasts, details: details) }

    /// A place by name: a curated park's exact short name, then, for a whole US state's name or code, only a
    /// saved spot of exactly that name ("Georgia" is no Georgian Bay, "Maryland" no park in Australia, "UT" no
    /// Utría; `inState` offers that state's places instead); a spot's or catalogue place's exact name, then
    /// a park whose name or an alias contains the words asked, then a spot or catalogue place whose name
    /// begins with, or contains, them. Never a place found only by its region, state or country.
    func park(named name: String) -> Park? {
        let folded=Park.folded(name)
        // An empty name matches every park in search; here it must match none.
        guard !folded.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        func exact(_ park: Park) -> Bool { Park.folded(park.shortName)==folded || Park.folded(park.name)==folded }
        if let park=parks.first(where: exact) { return park }
        if USStates.isState(folded: folded) { return others.first { $0.id.hasPrefix(Park.spotPrefix) && exact($0) } }
        // The cached search terms narrow the world first, so only a few names are folded per question.
        let named=others.filter { $0.isNamed(folded: folded) }
        if let place=named.first(where: exact) { return place }
        if let park=parks.first(where: { $0.isNamed(folded: folded) }) { return park }
        return named.first { Park.folded($0.shortName).hasPrefix(folded) || Park.folded($0.name).hasPrefix(folded) }
            ?? named.first { Park.folded($0.name).contains(folded) }
    }
    /// The places to offer when the words are a whole US state's name, or its code in capitals ("ME" is Maine,
    /// "me" the person asking), and no one place: Tonight's rule for a US starting point
    /// (`TonightReach.candidates`), so its national parks where one is open at night, else every place there.
    /// Every place there too where only one of its parks is open at night: asked about Idaho, Yellowstone would hide
    /// Craters of the Moon, and in New Mexico Carlsbad Caverns, beside White Sands (closed every night), would hide
    /// Chaco. Empty for anything else, and for a state with none.
    func inState(named name: String) -> [Park] {
        let folded=Park.folded(name), written=name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard USStates.isState(folded: folded), folded.count>2 || USStates.names[written] != nil, park(named: name)==nil else { return [] }
        let curated=Set(parks.map(\.id)), near=parks.filter { $0.isIn(state: folded) }
        let every=near+others.filter { !curated.contains($0.id) && $0.isIn(state: folded) }
        let offered=TonightReach.candidates(parks: near, places: every, originInUS: true)
        return offered.filter { !$0.closesAtNight }.count==1 ? every : offered
    }
    /// Where a place is, for a "parks near" record: a curated park's state as before ("Arches, UT"),
    /// a place abroad's region and country in the reader's language ("Eifel, North Rhine-Westphalia, Germany").
    static func locality(_ park: Park) -> String {
        guard park.isCatalogPlace, !park.countryCode.isEmpty else { return park.region }
        let country=Locale.current.localizedString(forRegionCode: park.countryCode) ?? park.countryCode
        return park.region.isEmpty || park.region==country ? country : "\(park.region), \(country)"
    }
    /// "2026-11-14" in the park's time zone, or tonight for "tonight", empty or unreadable text.
    func night(_ text: String, at park: Park) -> Date {
        day(text, at: park)?.evening(in: park) ?? park.currentNight(at: tonightClock)
    }
    /// A real calendar day within a year of tonight; nil for anything else (February 30, month 13,
    /// year 0, 9999), which the tools read as tonight rather than computing a night no one asked for.
    func day(_ text: String, at park: Park) -> TripDay? {
        guard let day=TripDay(iso: text) else { return nil }
        let tonight=TripDay(park.currentNight(at: tonightClock), calendar: park.calendar)
        return abs(tonight.days(to: day))<=366 ? day : nil
    }
    /// One line per night, worded like the app: score, band, what the score rests on, the Moon.
    /// `more`: sentences of what was asked about that night, after its own line and before the closure flag.
    func describe(_ night: Night, _ more: [String] = []) -> String {
        let park=night.park
        let basis=Self.basis(night)
        // In the reader's own decimal mark: the line is shown with the answer, and the grounding
        // check reads digits whatever separates them ("7,5" and "7.5" are both 7 and 5).
        let hours=night.sky.darkHours.formatted(.number.precision(.fractionLength(1)))
        let dark=night.sky.darkHours>0 ? String(localized: "\(hours) hours of true darkness") : String(localized: "no true darkness")
        let line=String(localized: "\(park.shortName); \(park.dayLabel(night.id)) (\(park.isoDay(night.id))); score \(night.score.value)/100 \(night.score.band.label); \(basis); \(night.sky.moon.name) \(Int((night.sky.moon.illumination*100).rounded()))% lit; \(dark)")+access(park)
        return flagged(Phrase.sentences([line]+more), at: park)
    }
    /// A record with the place's closure flag, else its safety flag, in Nyx's fixed words.
    private func flagged(_ record: String, at park: Park) -> String {
        let record=park.closesAtNight ? Phrase.sentences([record, NightGate.line]) : record
        if closed.contains(park.id) { return Phrase.sentences([record, OnDeviceGuide.closureRecord]) }
        return endangered.contains(park.id) ? Phrase.sentences([record, OnDeviceGuide.dangerRecord]) : record
    }
    /// A night's record (`describe`) with its place, night and score kept as data for the row.
    func fact(_ night: Night) -> GuideFact {
        GuideFact(text: describe(night), place: night.park, night: night.id, score: night.score.value, band: night.score.band.label)
    }
    /// What a record's clouds rest on, in the app's words.
    static func basis(_ night: Night) -> String {
        switch night.basis {
        case .forecast: return String(localized: "cloud forecast included, \(Int((night.cloudCover ?? 0).rounded()))% cloud")+limit(night)
        case .blended(_, let lead):
            let cover=Int((night.cloudCover ?? 0).rounded()), days=max(1, Int(lead.rounded()))
            // With no usual clouds for the place, the forecast counts as it stands (`Night.basisCaption`).
            return (night.usualCloud == nil ? String(localized: "early look: a \(cover)% cloud forecast \(days) days out, counted as it stands; no usual clouds are known for this place")
                : String(localized: "early look: a \(cover)% cloud forecast \(days) days out, eased toward usual clouds"))+limit(night)
        case .usual:
            // "Not yet" beyond the forecast's reach, "unavailable" within it, and never "usual clouds"
            // where none are known, as every surface says it (`Night.basisLine`).
            let words = switch (night.beyondForecast, night.usualCloud == nil) {
            case (true, false): String(localized: "no cloud forecast yet; scored with the park's usual clouds around the nearest new moon")
            case (false, false): String(localized: "cloud forecast unavailable; scored with the park's usual clouds around the nearest new moon")
            case (true, true): String(localized: "no cloud forecast yet; scored on the Moon and darkness only")
            case (false, true): String(localized: "cloud forecast unavailable; scored on the Moon and darkness only")
            }
            return words+(night.typicalClouds.map { "; "+String(localized: "typically: \($0)") } ?? "")+limit(night)
        }
    }
    /// "; Moonlight limits this night to 44." (or clouds, sky glow, smoke, short or no darkness) when a
    /// cap holds the score down, so the model never has to guess why a clear night scored low. In the
    /// app's own words for that cap (`DarknessScore.limitSentence`): a night with no true darkness is
    /// never said as short hours.
    private static func limit(_ night: Night) -> String { night.score.limitSentence(tonight: false).map { "; "+$0 } ?? "" }
    /// The access note, so the model never recommends a ferry-only park as a drive.
    func access(_ park: Park) -> String {
        park.accessNote.map { "; "+String(localized: "getting there: \($0)") } ?? ""
    }
    func bestNights(park name: String, from first: String, nights: Int, limit: Int = 5) -> [String] {
        bestNightFacts(park: name, from: first, nights: nights, limit: limit).map(\.text)
    }
    /// For a US state, the best night at each of its places, best first, so the answer can offer them.
    /// A closure counts against its park there, as wherever a best night is picked across parks (`NightPlanner.closurePenalty`).
    func bestNightFacts(park name: String, from first: String, nights: Int, limit: Int = 5) -> [GuideFact] {
        if let park=park(named: name) { return best(park, from: first, nights: nights, limit: limit).map(fact) }
        let each=inState(named: name).compactMap { best($0, from: first, nights: nights, limit: 1).first }
        guard !each.isEmpty else { return [GuideFact(text: Self.noMatch(name))] }
        return NightPlanner.ranked(each, closures: Dictionary(closed.map { ($0, "") }, uniquingKeysWith: { a, _ in a })).prefix(limit).map(fact)
    }
    private func best(_ park: Park, from first: String, nights: Int, limit: Int) -> [Night] {
        // A named day is that day's night (never one already past); anything else is tonight.
        // Tonight named by its date goes the tonight way, so just after sunrise it is still the Tonight tab's night.
        let tonight=TripDay(park.currentNight(at: tonightClock), calendar: park.calendar)
        return day(first, at: park).flatMap { $0 == tonight ? nil : $0 }.map { planner.bestNights([park], day: DateComponents(year: $0.year, month: $0.month, day: $0.day), count: min(30, max(1, nights)), now: now, limit: limit) }
            ?? planner.bestNights([park], from: tonightClock, count: min(30, max(1, nights)), now: now, limit: limit)
    }
    /// One night's record for each of a state's places, darkest first by the sky alone, as parks near a town are.
    private func nightFacts(_ places: [Park], on day: String, limit: Int) -> [GuideFact] {
        NightPlanner.ranked(places.map { planner.night($0, on: night(day, at: $0), now: now) }).prefix(limit).map(fact)
    }
    func whatsUp(park name: String, on day: String) -> [String] {
        whatsUpFacts(park: name, on: day).map(\.text)
    }
    /// For a US state, that night's record at each of its places, so the answer can offer them.
    func whatsUpFacts(park name: String, on day: String) -> [GuideFact] {
        guard let park=park(named: name) else {
            let offered=inState(named: name)
            return offered.isEmpty ? [GuideFact(text: Self.noMatch(name))] : nightFacts(offered, on: day, limit: 5)
        }
        let night=planner.night(park, on: night(day, at: park), now: now)
        let sky=WhatsUp(park: park, sky: night.sky, isTonight: night.id==park.currentNight(at: tonightClock), table: table,
                        aurora: AuroraForecast.item(aurora, park: park, sky: night.sky, now: now))
        return [fact(night)]+sky.items.prefix(4).map { item in
            GuideFact(text: String(localized: "\(park.shortName); \(park.dayLabel(night.id)); \(item.spoken)"), place: park, night: night.id, line: item.spoken)
        }
    }
    /// Where "near" is measured from: a park by its exact name, then a saved spot by its own ("Cabin" is never
    /// Cabinda), then a park by another whole name it goes by ("St. John"), then a city or town from the bundled list ("Denver", "Denver, CO"), then any park the app's search
    /// finds. A place whose whole name was asked for comes before a town that only begins with it ("Kruger", not
    /// Krugersdorp). Never a town for a US state's name or code (Montana, Bulgaria; "CA" as Cairo), but for those that are
    /// first a city (`USStates.cities`).
    func origin(named name: String) -> (label: String, latitude: Double, longitude: Double)? {
        let folded=Park.folded(name)
        func exact(_ park: Park) -> Bool { Park.folded(park.shortName)==folded || Park.folded(park.name)==folded }
        func at(_ park: Park) -> (label: String, latitude: Double, longitude: Double) { (park.shortName, park.latitude, park.longitude) }
        if let place=parks.first(where: exact) ?? others.first(where: { $0.id.hasPrefix(Park.spotPrefix) && exact($0) }) { return at(place) }
        // Then a park by another whole name of its own: St. John is the island of Virgin Islands before it is
        // Saint John, New Brunswick. Not one that is also a state or territory, which has rules of its own below.
        if !USStates.isState(folded: folded), let park=parks.first(where: { $0.isAlias(folded: folded) }) { return at(park) }
        let city=USStates.cities[folded]
        if !USStates.isState(folded: folded) || city != nil, let town=StartingPlaces.match(city ?? name, in: places) {
            if !town.whole, let place=others.first(where: { $0.isNamed(folded: folded) && exact($0) }) { return at(place) }
            return (town.place.label, town.place.latitude, town.place.longitude)
        }
        return park(named: name).map(at)
    }
    /// Parks and places within a straight-line radius of a starting park or town, darkest tonight first,
    /// as on Tonight: a closure never moves a place down the list, its line says so. Never a drive time. The radius and distances are in `system`'s unit: miles, or kilometres.
    func parksNear(park name: String, radius asked: Int, system: SearchRadius.System = .init(), limit: Int = 6) -> [String] {
        parksNearFacts(park: name, radius: asked, system: system, limit: limit).map(\.text)
    }
    func parksNearFacts(park name: String, radius asked: Int, system: SearchRadius.System = .init(), limit: Int = 6) -> [GuideFact] {
        guard let origin=origin(named: name) else {
            // A US state: tonight at each of its places, with no distance, since there is no one point to measure from.
            let offered=inState(named: name)
            return offered.isEmpty ? [GuideFact(text: Self.noMatchOrTown(name))]
                : nightFacts(offered, on: "tonight", limit: limit)
        }
        let radius=Self.toolRadius(asked, system)
        func inReach(_ places: [Park]) -> [(Park, Double)] {
            places.compactMap { park -> (Park, Double)? in
                let distance=Park.distance(origin.latitude, origin.longitude, park.latitude, park.longitude)/system.meters
                return distance<=radius ? (park, distance) : nil
            }
        }
        // Tonight's rule (`TonightReach`): from a US starting point with only US places in range, the
        // national parks, where one is open at night; otherwise every place in range, the darkest skies weighed first when there are many.
        var near=inReach(parks)
        var shortlisted:(ranked:Int,of:Int)?
        if !others.isEmpty {
            let curated=Set(parks.map(\.id))
            let all=near+inReach(others).filter { !curated.contains($0.0.id) }
            let distances=Dictionary(all.map { ($0.0.id, $0.1) }, uniquingKeysWith: { a, _ in a })
            let chosen=TonightReach.candidates(parks: near.map(\.0), places: all.map(\.0), originInUS: USOutline.contains(latitude: origin.latitude, longitude: origin.longitude))
            // Too many to work out here (a wide radius abroad holds thousands): the darkest skies nearest,
            // said as such in a record of its own, as Plan's best nights says it, since a place beyond them may lead.
            let pool=chosen.count>TonightReach.shortlistSize ? TonightReach.shortlist(chosen, latitude: origin.latitude, longitude: origin.longitude) : chosen
            if pool.count<chosen.count { shortlisted=(pool.count, chosen.count) }
            near=pool.compactMap { park in distances[park.id].map { (park, $0) } }
        }
        let tonight=Dictionary(near.map { ($0.0.id, planner.night($0.0, on: $0.0.currentNight(at: tonightClock), now: now)) }, uniquingKeysWith: { a, _ in a })
        // Darkest first, by the sky alone as on Tonight: a closed park keeps its place and its record says it
        // is closed; one that closes every night comes last (`NightPlanner.openAtNightFirst`).
        let ranked=near.sorted { a, b in
            guard let x=tonight[a.0.id], let y=tonight[b.0.id] else { return a.1<b.1 }
            return NightPlanner.better(x, y)
        }.prefix(limit)
        // The nearest dark sky on the light map when what is in reach is bright or absent (`DarkerSky`,
        // Tonight's rule and words), as one more record: no name, no score, said as an estimate.
        let darker=DarkerSky.offer(from: (origin.latitude, origin.longitude), radiusMeters: radius*system.meters,
                                   darkestInReach: DarkerSky.darkestInReach(near.map(\.0)), system: system, grid: grid, onLand: onLand).map { DarkerSky.record($0, from: origin.label, system: system) }
        let partial=shortlisted.map { String(localized: "Ranked from the \($0.ranked) places with the darkest skies nearest \(origin.label), of \($0.of) in reach.") }
        let farther=[partial, darker].compactMap { $0 }.map { GuideFact(text: $0) }
        guard !ranked.isEmpty else {
            return [GuideFact(text: Self.noneWithin(Int(radius), of: origin.label, system: system))]+farther
        }
        return ranked.map { park, distance in
            let night=tonight[park.id], basis=night.map(Self.basis) ?? "", whole=Int(distance.rounded()), score=night?.score.value ?? 0, band=night?.score.band.label ?? ""
            let (detail, line)=Self.nearRecord(park.shortName, region: Self.locality(park), whole: whole, from: origin.label, score: score, band: band, system: system)
            let record=line+(basis.isEmpty ? "" : "; "+basis)+access(park)
            return GuideFact(text: flagged(record, at: park),
                             place: park, night: night?.id, score: night?.score.value, band: night?.score.band.label, detail: detail)
        }+farther
    }
    /// A "parks near" record's distance and its line: "Arches, UT; 1 mile straight-line from Moab; tonight
    /// 88/100 Excellent". The distance comes from its own key, so "1 mile" keeps its plural form inside the
    /// record. `bundle` and `locale` are the app's own except where a test reads another language.
    static func nearRecord(_ name: String, region: String, whole: Int, from origin: String, score: Int, band: String,
                           system: SearchRadius.System, bundle: Bundle? = nil, locale: Locale = .current) -> (detail: String, line: String) {
        let detail=system == .miles ? String(localized: "\(whole) miles straight-line from \(origin)", bundle: bundle, locale: locale)
                                    : String(localized: "\(whole) km straight-line from \(origin)", bundle: bundle, locale: locale)
        return (detail, String(localized: "\(name), \(region); \(detail); tonight \(score)/100 \(band)", bundle: bundle, locale: locale))
    }
    /// Nothing in reach: "No parks or dark-sky places within 200 miles of Chicago, straight-line."
    static func noneWithin(_ radius: Int, of origin: String, system: SearchRadius.System) -> String {
        system == .miles ? String(localized: "No parks or dark-sky places within \(radius) miles of \(origin), straight-line.")
            : String(localized: "No parks or dark-sky places within \(radius) km of \(origin), straight-line.")
    }
    /// The radius a tool may ask for, kept to 10–1,500 miles or 10–2,500 km.
    static func toolRadius(_ asked: Int, _ system: SearchRadius.System) -> Double { Double(min(system == .miles ? 1500 : 2500, max(10, asked))) }
    /// What a tool says when no place has the name asked for.
    static func noMatch(_ name: String) -> String { String(localized: "No park or dark-sky place matched \"\(name.prefix(60))\".") }
    private static func noMatchOrTown(_ name: String) -> String { String(localized: "No park, dark-sky place or town matched \"\(name.prefix(60))\".") }

    // MARK: The next meteor shower

    /// A shower's places at most: with four, its records came to about 550 tokens of the model's small context in English,
    /// before the short sentence each may carry where another night there scores higher (`ShowerPlan.Row.whyThisNight`).
    static let showerRows=4
    /// Where to watch the next notable shower, or the one named: `ShowerPlanner`'s own answer, as the Shower page and Siri
    /// give it. First a record in the planner's words (the peak, which places were weighed, or that there is nowhere
    /// to go and why), then the best places in its order, each a night's record (`describe`) with the meteors
    /// expected, the best moment and why not a higher night. Where the next shower has nowhere to go, a last record for the first
    /// later one that has (`ShowerPlanner.later`), to cite like any other. Nothing here is ranked or worded again.
    /// `name`: a place, a town, a US state, or "any" for the places in reach. `asked`: a shower, or "next".
    func showerFacts(place name: String, shower asked: String) -> [GuideFact] {
        guard let pool=showerPool(name) else { return [GuideFact(text: Self.noMatchOrTown(name))] }
        let named=ShowerPlanner.named(asked, table: table), only=coming(named)
        if only==nil, let weak=named.first {
            return [GuideFact(text: String(localized: "\(weak.localizedName): not a notable shower, so Nyx plans no night for it.", comment: "Ask Nyx was asked about a weak meteor shower. The shower's name leads. Notable is Nyx's word for a shower strong enough to plan a night for."))]
        }
        let closures=Dictionary(closed.map { ($0, "") }, uniquingKeysWith: { a, _ in a })
        guard let plan=planner.nextShower(among: pool.places, now: now, closures: closures, only: only?.shower.code, table: table) else { return [] }
        let later=planner.laterShower(after: plan, among: pool.places, closures: closures, table: table)
        let shown=plan.rows.prefix(Self.showerRows)
        // Which places were weighed says nothing about a date that rests on none.
        let about=plan.state == .quiet ? [later == nil ? "" : pool.scope ?? ""] : [pool.scope ?? ""]+plan.notes+[shown.contains { $0.closure != nil } ? BestNightsInReach.closureNote : ""]
        func record(_ row: ShowerPlan.Row, _ lead: String) -> GuideFact {
            let more=[lead, row.bestMoment() ?? "", row.whyThisNight ?? ""].filter { !$0.isEmpty }
            return GuideFact(text: describe(row.night, more), place: row.park, night: row.night.id, score: row.night.score.value, band: row.night.score.band.label, detail: Phrase.sentences(more))
        }
        var facts=[GuideFact(text: Sentences.join([plan.message() ?? Sentences.end(plan.headline)]+about))]+shown.map { record($0, $0.meteorLine) }
        if let later, let row=later.recommended, let sentence=later.laterSentence() { facts.append(record(row, sentence)) }
        return facts
    }
    private func coming(_ named: [SkyAlmanac.MeteorShower]) -> ShowerPlanner.Return? {
        let codes=Set(named.map(\.code))
        return codes.isEmpty ? nil : ShowerPlanner.returns(at: now, table: table).first { codes.contains($0.shower.code) }
    }
    /// "any" and what a model writes in its place: read before any name, since "any" is in "Canyonlands".
    private static let anywhere: Set<String>=["", "any", "anywhere", "any place", "here", "near me", "nearby", "in reach"]
    /// The places a shower question weighs, which they are where the question left it open, and their name in the lookup line.
    private func showerPool(_ name: String) -> (places: [Park], scope: String?, label: String)? {
        if Self.anywhere.contains(Park.folded(name)) {
            if let reach { return (reach.places, reach.scope(), String(localized: "places in reach", comment: "Ends a line of what Ask Nyx looked up: \"Next meteor shower · places in reach\". Reach: the places within the person's radius.")) }
            return (parks, NextShowerAnswer.amongParks, String(localized: "US national parks"))
        }
        let state=inState(named: name)
        if !state.isEmpty { return (state, nil, lookupName(name)) }
        guard let origin=origin(named: name) else { return nil }
        if let place=(parks+others).first(where: { $0.shortName==origin.label && $0.latitude==origin.latitude && $0.longitude==origin.longitude }) { return ([place], nil, place.shortName) }
        // A town: the places around it, within the person's own radius.
        let radius=reach?.radiusMeters ?? SearchRadius.standard()
        let near=PlacesInReach(places: PlacesInReach.around(latitude: origin.latitude, longitude: origin.longitude, radiusMeters: radius, parks: parks, others: others), origin: origin.label, radiusMeters: radius)
        return (near.places, near.scope(), origin.label)
    }
    /// "Next meteor shower · Big Bend", "Geminids · places in reach".
    func showerLookup(place name: String, shower asked: String) -> String {
        [coming(ShowerPlanner.named(asked, table: table))?.shower.localizedName ?? ShowerPlan.title, showerPool(name)?.label ?? lookupName(name)].joined(separator: " · ")
    }
}

/// Numbers every record the model sees, injected or looked up, so a citation can be checked, and
/// keeps the lookups the tools made in plain words, so Ask Nyx can show its work as it happens.
/// Made with a session (its tools hold it) and reset for each question, so a session prepared
/// ahead of the question answers from the records and the lookup of the moment it is asked.
nonisolated final class GuideLedger: Sendable {
    private struct State {
        var firstID: Int
        var records: [GuideFact]=[]
        var lookups: [String]=[]
        var lookup: NightLookup?
        var onAdd: (@Sendable ([String]) -> Void)?
    }
    private let state: Mutex<State>
    init(firstID: Int, lookup: NightLookup?=nil) { state=Mutex(State(firstID: firstID, lookup: lookup)) }
    var firstID: Int { state.withLock { $0.firstID } }
    /// What the tools look up in: the parks, forecasts and clock of the question being answered.
    var lookup: NightLookup? { state.withLock { $0.lookup } }
    /// A new question: records numbered from `firstID`, no lookups yet, and `onAdd` told of each
    /// lookup (with the whole list so far) as a tool makes it.
    func reset(firstID: Int, lookup: NightLookup?, onAdd: (@Sendable ([String]) -> Void)?=nil) {
        state.withLock { $0=State(firstID: firstID, lookup: lookup, onAdd: onAdd) }
    }
    /// Adds records and returns them as "ID n: …" lines for the model. `lookup` is what was looked
    /// up, in plain words ("Best nights · Arches · 30 nights from Oct 9"), for the person.
    func add(_ lines: [String], lookup: String?=nil) -> String {
        add(lines.map { GuideFact(text: $0) }, lookup: lookup)
    }
    /// The same, keeping each record's place, night and score for its row (`facts`).
    func add(_ facts: [GuideFact], lookup: String?=nil) -> String {
        let (numbered, lookups, onAdd)=state.withLock { state -> (String, [String], (@Sendable ([String]) -> Void)?) in
            let numbered=facts.map { fact in state.records.append(fact); return "ID \(state.firstID+state.records.count-1): \(fact.text)" }.joined(separator: "\n")
            if let lookup { state.lookups.append(lookup) }
            return (numbered, state.lookups, lookup == nil ? nil : state.onAdd)
        }
        onAdd?(lookups)
        return numbered
    }
    /// The records' words, as the model read them.
    var all: [String] { state.withLock { $0.records.map(\.text) } }
    var facts: [GuideFact] { state.withLock { $0.records } }
    var lookups: [String] { state.withLock { $0.lookups } }
    var ids: Set<Int> { state.withLock { Set($0.firstID..<($0.firstID+$0.records.count)) } }
}

nonisolated extension NightLookup {
    /// The day a tool was asked about, as the person reads it: "Oct 9", or "tonight" for "tonight",
    /// empty or unreadable text (the tools then use tonight too).
    func lookupDay(_ text: String, at park: Park?) -> String? {
        guard let day=TripDay(iso: text) else { return nil }
        let zone=park?.timeZone ?? .current
        var calendar=Calendar(identifier: .gregorian)
        calendar.timeZone=zone
        guard let date=calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) else { return nil }
        return date.formatted(Park.nightStyle(timeZone: zone).month(.abbreviated).day())
    }
    /// A park as the person knows it, or the words the model used when none matched.
    fileprivate func lookupName(_ name: String) -> String {
        park(named: name)?.shortName ?? String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
    }
    /// "Best nights · Arches · 30 nights from Oct 9", from the tool's own arguments.
    func bestNightsLookup(park name: String, from first: String, nights: Int) -> String {
        let count=min(30, max(1, nights)), place=lookupName(name)
        guard let day=lookupDay(first, at: park(named: name)) else { return String(localized: "Best nights · \(place) · \(count) nights from tonight") }
        return String(localized: "Best nights · \(place) · \(count) nights from \(day)")
    }
    /// "What's up · Arches · Oct 9".
    func whatsUpLookup(park name: String, on day: String) -> String {
        let place=lookupName(name)
        guard let date=lookupDay(day, at: park(named: name)) else { return String(localized: "What's up · \(place) · tonight") }
        return String(localized: "What's up · \(place) · \(date)")
    }
    /// "Parks near · Joshua Tree · within 200 mi", in the tool's unit, straight-line as the tool is. A US
    /// state is answered by its places tonight, with no radius, so its line is "What's up · Montana · tonight".
    func parksNearLookup(park name: String, radius asked: Int, system: SearchRadius.System = .init()) -> String {
        if origin(named: name)==nil, !inState(named: name).isEmpty { return whatsUpLookup(park: name, on: "tonight") }
        let place=origin(named: name)?.label ?? lookupName(name)
        return String(localized: "Parks near · \(place) · within \(SearchRadius.format(Self.toolRadius(asked, system), system))")
    }
}

nonisolated struct BestNightsTool: Tool {
    let name="bestNights"
    let description="Ranks one place's coming nights by Nyx's darkness score, best first. Returns computed records with IDs to cite."
    @Generable struct Arguments {
        @Guide(description: "A park or dark-sky place by name, for example Joshua Tree")
        var park: String
        @Guide(description: "First night as YYYY-MM-DD, or tonight")
        var firstNight: String
        @Guide(description: "How many nights to compare, 1 to 30", .range(1...30))
        var nights: Int
    }
    let ledger: GuideLedger
    @concurrent func call(arguments: Arguments) async throws -> String {
        guard let lookup=ledger.lookup else { return "" }
        return ledger.add(lookup.bestNightFacts(park: arguments.park, from: arguments.firstNight, nights: arguments.nights),
                          lookup: lookup.bestNightsLookup(park: arguments.park, from: arguments.firstNight, nights: arguments.nights))
    }
}
nonisolated struct WhatsUpTool: Tool {
    let name="whatsUp"
    let description="What is in one place's sky on one night: the score, the Milky Way core, planets, a meteor shower or an eclipse. Returns computed records with IDs."
    @Generable struct Arguments {
        @Guide(description: "A park or dark-sky place by name, for example Big Bend")
        var park: String
        @Guide(description: "The night as YYYY-MM-DD, or tonight")
        var night: String
    }
    let ledger: GuideLedger
    @concurrent func call(arguments: Arguments) async throws -> String {
        guard let lookup=ledger.lookup else { return "" }
        return ledger.add(lookup.whatsUpFacts(park: arguments.park, on: arguments.night), lookup: lookup.whatsUpLookup(park: arguments.park, on: arguments.night))
    }
}
nonisolated struct ShowerPlanTool: Tool {
    let name="showerPlan"
    let description="Where and when to watch a meteor shower: the next one worth a plan, or one by name, with the places Nyx ranks first, their night, score and meteors an hour. Returns computed records with IDs to cite."
    @Generable struct Arguments {
        @Guide(description: "A park, dark-sky place, town or US state by name, or any for the places in the person's reach")
        var place: String
        @Guide(description: "A meteor shower by name, for example Geminids, or next")
        var shower: String
    }
    let ledger: GuideLedger
    @concurrent func call(arguments: Arguments) async throws -> String {
        guard let lookup=ledger.lookup else { return "" }
        return ledger.add(lookup.showerFacts(place: arguments.place, shower: arguments.shower), lookup: lookup.showerLookup(place: arguments.place, shower: arguments.shower))
    }
}
nonisolated struct ParksNearTool: Tool {
    let name="parksNear"
    /// Miles where the person's roads are signed in miles, kilometres elsewhere (`SearchRadius`).
    var description: String {
        "Parks and dark-sky places within a straight-line radius of a starting place or town, with tonight's score. The radius and distances are straight-line \(system == .miles ? "miles" : "kilometers"), never drive times."
    }
    @Generable struct Arguments {
        @Guide(description: "The starting park or place, or a city or town such as Denver")
        var park: String
        @Guide(description: "Straight-line radius, in the unit the tool's description names", .range(10...2500))
        var radius: Int
    }
    let ledger: GuideLedger
    var system=SearchRadius.System()
    @concurrent func call(arguments: Arguments) async throws -> String {
        guard let lookup=ledger.lookup else { return "" }
        return ledger.add(lookup.parksNearFacts(park: arguments.park, radius: arguments.radius, system: system),
                          lookup: lookup.parksNearLookup(park: arguments.park, radius: arguments.radius, system: system))
    }
}
