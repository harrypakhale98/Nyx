import Foundation

/// What an NPS alert means for someone driving to a park at night, most serious first. A closure
/// is a road, trail, campground, area or the park itself shut; amenity notices (fuel, phones,
/// water, a visitor center's hours) never stand beside the score, however NPS files them.
nonisolated enum AlertKind: Int, Comparable, Sendable {
    case closure, danger, caution, notice
    static func < (a: Self, b: Self) -> Bool { a.rawValue<b.rawValue }
}
extension ParkAlert {
    /// Keyword rules with NPS's own category. They lean toward calling something a closure: the
    /// worst outcome is a long drive to a closed road, so anything that reads as a closure of a
    /// place counts, and so does anything NPS files as "Park Closure" unless it is only about an
    /// amenity ("No Water or Bathrooms at Kīpahulu", "Gas Pumps … Closed at Night").
    /// A reopening is not a closure only when the headline says it has already happened ("Tioga Road
    /// Has Reopened", "Road Reopened After Closure"; "Now Open" only when NPS did not file it as a
    /// closure), with nothing to say it is still to come or only in part ("Reopens May 30", "Expected
    /// to Reopen", "Reopening Delayed", "Partial Reopening", "Will Reopen When Safe", "Open Until
    /// Dusk") and nothing still
    /// shut ("Road Reopened, Trail Closed"). When in doubt, a closure: a missed one is the worst
    /// outcome, a closure shown that has just ended only costs a check.
    nonisolated var kind: AlertKind {
        let text = " " + Park.folded(title) + " "
        func has(_ words: [String]) -> Bool { words.contains { text.contains(" \($0) ") } }
        // Something still shut, in any of the closure words, except a closure named as over ("Road
        // Reopened After Closure", "Trail Reopened After Being Closed for Repairs").
        let over=["after being closed","was closed","had been closed","after closure","after a closure","after the closure","following closure",
                  "following a closure","following the closure","after weeklong closure","following winter closure","after winter closure"]
        var rest=text
        for phrase in over { rest=rest.replacingOccurrences(of: " \(phrase) ", with: " ") }
        let shutNow=has(["remains closed","remain closed","still closed","stays closed","remains shut","still shut","remains inaccessible","remains impassable"])
            || Self.closureWords.contains { rest.contains(" \($0) ") }
        let settled = !has(Self.notYetWords) && !shutNow
        // Only a reopening in the past tense lifts what NPS files as a closure: "Road Is Open to
        // High-Clearance Vehicles" under "Park Closure" still stands beside the score.
        let reopened=has(["reopened"]) && settled
        let openNow=reopened || has(["now open","is open","are open"]) && settled
        let closing = !openNow && has(Self.closureWords)
        let amenityOnly=has(Self.amenityWords) && !has(Self.placeWords)
        let category=category.lowercased()
        if (closing || category.contains("closure") && !reopened) && !amenityOnly { return .closure }
        if category.contains("danger") { return .danger }
        if category.contains("caution") { return .caution }
        return .notice
    }
    /// Words that make a reopening still to come, uncertain or partial ("to reopen", "until", a date).
    /// "Sun" is left out: "Going-to-the-Sun Road Has Reopened" is a reopening.
    private nonisolated static let notYetWords=["reopens","reopen","reopening","to open","will","would","may","might","could","expected","expects",
        "anticipated","scheduled","planned","tentative","tentatively","pending","delayed","delay","delays","postponed","soon","later","next","until",
        "tomorrow","tonight","partial","partially","part","portion","only","limited","restricted","restrictions","except","but","weather","conditions",
        "pedestrians","pedestrian","hikers","hiker","bikes","bicycles","bicyclists","cyclists","foot","walkers","mile","miles","between",
        "when","if","seasonal","season","hours","daytime","day use","weekends","weekend",
        "january","february","march","april","june","july","august","september","october","november","december",
        "jan","feb","mar","apr","jun","jul","aug","sep","sept","oct","nov","dec",
        "monday","tuesday","wednesday","thursday","friday","saturday","sunday","mon","tue","tues","wed","thu","thur","thurs","fri","sat"]
    private nonisolated static let closureWords=["closed","closure","closures","closes","closing","shut","shutdown","inaccessible","impassable",
        "no access","out of service","washed out","not accessible"]
    private nonisolated static let amenityWords=["gas","fuel","pump","pumps","store","shop","gift","restaurant","cafe","dining","food","lodging","lodge",
        "phone","phones","wifi","internet","cell","water","potable","bathroom","bathrooms","restroom","restrooms","toilet","toilets","shower","showers",
        "laundry","elevator","charging","charger","ev","museum","exhibit","gallery","theater","bookstore","rental","rentals","tour","tours","ticket",
        "tickets","fee","fees","cashless","shuttle","shuttles","visitor center","contact station","ranger station"]
    private nonisolated static let placeWords=["road","roads","rd","highway","hwy","drive","route","sr","bridge","trail","trails","trailhead","trailheads",
        "path","towpath","boardwalk","campground","campgrounds","camping","camp","camps","campsite","campsites","backcountry","area","areas","section",
        "park","entrance","gate","loop","pass","overlook","viewpoint","vista","island","islands","key","beach","lake","river","creek","wash","canyon",
        "basin","dunes","district","unit","summit","ferry","launch","landing","dock","harbor","corridor","wilderness","zone","site","sites"]
    /// The headline as Nyx shows it: NPS's Title Case turned into a sentence, names kept.
    nonisolated func displayTitle(park: Park) -> String { AlertText.sentenceCase(title, names: AlertText.names(park)) }
}
nonisolated enum AlertRanking {
    /// Closures first, then danger, caution and notices; NPS's order within each.
    static func ranked(_ alerts: [ParkAlert]) -> [ParkAlert] {
        alerts.enumerated().sorted { ($0.element.kind, $0.offset)<($1.element.kind, $1.offset) }.map(\.element)
    }
    /// The one alert that stands beside the score: a true closure, never an amenity notice.
    static func closure(_ alerts: [ParkAlert]) -> ParkAlert? { alerts.first { $0.kind == .closure } }
    /// The danger alert said beside the score when no closure stands there (`summary`); Apple Watch
    /// is handed it as a line of its own (`WatchContext.dangers`).
    static func danger(_ alerts: [ParkAlert]) -> ParkAlert? { closure(alerts) == nil ? alerts.first { $0.kind == .danger } : nil }
    /// What the last park update says beside a park's score, in one line: its closure, else a
    /// danger alert, else what `nothingListed` says. The iPhone's park page and Tonight, and Vision Pro.
    static func summary(_ alerts: [ParkAlert], park: Park) -> String {
        if let closure=closure(alerts) { return closure.displayTitle(park: park) }
        if let danger=danger(alerts) { return danger.displayTitle(park: park) }
        return nothingListed(alerts, park: park)
    }
    /// The line where the last park update lists no closure and no danger alert, in Nyx's fixed words and never
    /// the Park Service's, so Ask Nyx's records say it too. At a park that closes every night it stands under
    /// "Park closes at night" (`NightGate`), where "No closures" would read as the opposite: only the cue to
    /// read the park's alerts is said there.
    static func nothingListed(_ alerts: [ParkAlert], park: Park) -> String {
        if alerts.isEmpty { return String(localized: "No alerts in the last park update. Confirm access before travel.") }
        if park.closesAtNight { return String(localized: "Check all park alerts before you go.") }
        return String(localized: "No closures in the last park update. Check all park alerts before you go.")
    }
}
// The closure's own line (`ClosureLine`) is in Sentences.swift, which Apple Watch compiles too.
extension ParkAlertsCache {
    /// The park's danger alert where no closure stands (`AlertRanking.danger`), worded as beside the score.
    nonisolated func danger(for park: Park) -> String? {
        guard let code=park.nps, let listed=alerts[code] else { return nil }
        return AlertRanking.danger(listed)?.displayTitle(park: park)
    }
    /// The park's closure as Nyx words it beside the score; nil without one, or when this update
    /// does not cover the park.
    nonisolated func closure(for park: Park) -> String? {
        guard let code=park.nps, let listed=alerts[code] else { return nil }
        return AlertRanking.closure(listed)?.displayTitle(park: park)
    }
}
/// NPS headlines are mostly Title Case ("Notch Trail Closure for Repairs"); Nyx's voice is
/// sentence case. Only words known to be ordinary are lowered, so names survive: the park's own
/// names, acronyms, words before a number ("Mile 30", but never a joining word: "after 10 a.m."),
/// the month May where the verb cannot stand ("through May", but "may affect"), a lettered place ("Loop A"),
/// place words that continue a name ("Hoh River Bridge"), and anything unfamiliar where a name
/// stands: it leads the headline ("Gifford House closed"), ends in a place word ("West Rim
/// Trailhead") or follows "at", "near" or "along". An unfamiliar word anywhere else may be a name or
/// an ordinary word Nyx does not know ("Wildfire Recovery"), and Nyx does not guess: the whole headline
/// is then left exactly as NPS wrote it, never half lowered. So is one already in sentence case, or
/// in capitals throughout.
nonisolated enum AlertText {
    /// What became of a headline's word: lowered (or never capitalised), kept for a reason of its own, a
    /// place word kept after a name, or unfamiliar.
    private enum Word { case lowered, kept, place, unfamiliar }
    static func names(_ park: Park) -> Set<String> {
        let phrases=[park.name, park.shortName]+(Park.aliases[park.id] ?? [])+park.viewingSpots.map(\.name)
        // Generic words in park names ("National Park", "and") are not names on their own.
        return Set(phrases.flatMap { Park.folded($0).split(separator: " ").map(String.init) }).subtracting(["national","park","parks","and","of","the","preserve","state","visitor","center"])
    }
    static func sentenceCase(_ title: String, names: Set<String> = []) -> String {
        let tokens=title.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        func core(_ token: String) -> String { token.trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).inverted) }
        guard title.contains(where: \.isLowercase) else { return title }
        let later=tokens.dropFirst().map(core).filter { $0.count>=4 }
        let capitalised=later.filter { $0.first?.isUppercase == true }.count
        guard later.count>=2, Double(capitalised)>=0.75*Double(later.count) else { return title }
        func ordinary(_ word: String) -> Bool {
            word.split(separator: "-").map { Park.folded(String($0)) }.allSatisfy { common.contains($0) || placeNouns.contains($0) }
        }
        var out: [String]=[], words: [Word]=[], leading: Set<Int>=[]
        var name=false
        for (index, token) in tokens.enumerated() {
            let word=core(token), lower=Park.folded(word)
            let previous=index>0 ? tokens[index-1] : ""
            let clause=index==0 || [":",";",".","?","!"].contains { previous.hasSuffix($0) } || previous=="-" || previous=="–"
            let next=tokens.indices.contains(index+1) ? core(tokens[index+1]) : ""
            let nextIsNumber=next.first?.isNumber == true && !joining.contains(lower)
            let before=Park.folded(previous), after=Park.folded(next)
            let mayLake=lower=="may" && after=="lake" // Yosemite's.
            guard let first=word.first, first.isUppercase else { out.append(token); words.append(.lowered); name=false; continue }
            if clause || word.count>=2 && word==word.uppercased() || word.contains(where: \.isNumber) || nextIsNumber
                || names.contains(lower) || properNouns.contains(lower) || mayLake {
                out.append(token); words.append(.kept)
                name = !common.contains(lower) || names.contains(lower) || properNouns.contains(lower) || mayLake
                if clause && (name || lower=="the") { leading.insert(index) }
                continue
            }
            // The month May, and the letter of a loop, area or lot: capitals that carry meaning and begin no name.
            let numbered=index>1 ? Park.folded(tokens[index-2]) : ""
            let isDay=Int(before).map { (1...31).contains($0) } == true && numbered != "mile" && !lettered(numbered)
            if lower=="may" && (beforeMonth.contains(before) || afterMonth.contains(after) || isDay) || word.count==1 && lettered(before) {
                out.append(token); words.append(.kept); name=false; continue
            }
            if placeNouns.contains(lower) && name { out.append(token); words.append(.place); continue }
            // "West Rim Trailhead": a direction before an unfamiliar name is part of it.
            if directions.contains(lower), next.first?.isUppercase == true, !ordinary(next) { out.append(token); words.append(.kept); name=true; continue }
            if ordinary(word) { out.append(token.lowercased()); words.append(.lowered); name=false; continue }
            out.append(token); words.append(.unfamiliar); name=true
        }
        // Every run of kept words that holds an unfamiliar one must stand where a name does.
        var start=0
        while start<words.count {
            guard words[start] != .lowered else { start+=1; continue }
            let end=words[start...].firstIndex(of: .lowered) ?? words.count
            if let last=words[start..<end].lastIndex(of: .unfamiliar), !leading.contains(start), !words[last..<end].contains(.place),
               !(start>0 && ["at","near","along"].contains(Park.folded(tokens[start-1]))) { return title }
            start=end
        }
        return out.joined(separator: " ")
    }
    /// Joining words, which no number turns into a name ("After 10 a.m.", "Until 5").
    private static let joining: Set<String>=["a","an","the","and","or","of","at","in","on","by","from","to","with","without","for","as","but","past",
        "beyond","until","through","after","before","during","between","near","along"]
    /// What stands before the month May and never before the verb ("Until May"), and what stands after it and
    /// never after the verb ("May through September"; nothing at all: "Closed Until Late May").
    private static let beforeMonth: Set<String>=["until","till","through","in","by","since","before","after","from","to","of","during","between"]
    private static let afterMonth: Set<String>=["","through","to","until","and","due"]
    /// Whether a lone letter or a number after this word names one of several ("Loop A", "Lot B", "Route 9").
    private static func lettered(_ word: String) -> Bool { placeNouns.contains(word) || ["lot","section","site","zone"].contains(word) }
    private static let directions: Set<String>=["north","south","east","west","northern","southern","eastern","western","upper","lower","inner","outer"]
    /// Words that end a name ("Glacier Point Road"): kept after a name, lowered otherwise.
    private static let placeNouns: Set<String>=["road","trail","bridge","highway","drive","route","campground","trailhead","boardwalk","overlook","loop",
        "path","island","islands","lake","river","creek","wash","canyon","mountain","mountains","beach","dunes","basin","pass","falls","springs","point",
        "peak","valley","key","cove","volcano","glacier","lagoon","harbor","landing","entrance","gate","center","station","district","unit","area","park"]
    private static let properNouns: Set<String>=["january","february","march","april","june","july","august","september","october","november",
        "december","monday","tuesday","wednesday","thursday","friday","saturday","sunday","christmas","thanksgiving","moon","sun","milky","way","national","american","native"]
    /// Ordinary words that NPS headlines capitalise. Anything not here may be a name (`sentenceCase`).
    private static let common: Set<String>=Set("""
        closed closure closures close closes closing open opens opened reopen reopens reopened reopening partial partially temporary temporarily \
        seasonal seasonally due to for and or of the a an at in on by from with without near past beyond until through after before during between \
        is are be been may will now currently current all some most other new recent recently only not no remains remain still repairs repair \
        construction work maintenance project projects improvements improvement rehabilitation replacement damage damaged flood flooding floods \
        storm storms rain rains snow ice fire fires wildfire wildfires smoke hazard hazards hazardous conditions condition alert alerts update \
        updates notice warning caution danger dangerous safety safe access accessible inaccessible limited restricted restrictions restriction \
        delays delay traffic expect expected long lines waits wait high low heavy visitation parking lot lots areas section sections side end \
        north south east west northern southern eastern western upper lower entire road roads trail trails bridge highway drive route campground \
        campgrounds camping camp campsite sites site trailhead trailheads boardwalk overlook park entrance gate loop path district unit island \
        lake river creek wash canyon mountain beach dunes basin pass gas fuel pumps pump station store shop gift restaurant lodging phones phone \
        water bathrooms restrooms restroom elevator charging service services unavailable available out down visitor center centers hours fees fee \
        cashless tickets ticket required permit permits reservation reservations rentals rental tour tours night nights day days week weekday \
        weekdays weekend weekends daily overnight tree trees removal cattle guard second first third scheduled vehicle vehicles large small rv \
        trailer trailers pets pet bear bears activity wildlife increased elevated levels toxic algae algal bloom blooms harmful heat hot \
        excessive humidity burn ban stage volcanic unrest eruption rockfall landslide washout washed crossing crossings deep stream \
        temperatures forecast higher than more less please use aware stay away report contact crews responding moved moves fully collection \
        infrastructure planning ahead transportation ride share prepared being backcountry primitive developed burned critical inner outer \
        main scenic tips trip entry timed footwear items worn used caves allowed boat boats launch dock docks ferry ferries landing landings \
        boater boaters paddling navigation break ins break-ins theft vehicle-break warning warnings watch information info other multiple \
        tent tents corridor zone wilderness summit sunrise sunset season status get your you we our this that these those them their \
        repaired repairing closing reopening approved trailheads shoulder speed limits limit much inside surrounding highways risk \
        flash debris area-wide rabies tests positive urged potential health advisory e coli emergency drought shutoff shutoffs suspended avoid hiking winter
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
