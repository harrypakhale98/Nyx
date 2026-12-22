import Foundation
import Testing
import UIKit
@testable import Nyx

/// "Next meteor shower" in Siri, Shortcuts and Ask Nyx: the planner's answer (`ShowerPlanner`), for the places the Shower page
/// ranks, in its words. Siri itself and the language model are out of a unit test's reach: these are the pure functions they call.
@MainActor struct NextShowerTests {
    private let geminids: Date
    init() throws { geminids = try date("2026-12-10T20:00:00Z") }
    private func plan(_ ids: [String], at now: Date, closures: [String: String] = [:], dangers: [String: String] = [:], only: String? = nil) throws -> ShowerPlan {
        try #require(NightPlanner(forecasts: [:]).nextShower(among: ids.map { try park($0) }, now: now, closures: closures, dangers: dangers, only: only))
    }
    private let scope = "Among places within 200 mi of Chicago, straight-line."

    // MARK: Siri's words

    /// One place and one night, then which places were weighed; with no screen in view, two sentences and no scope.
    @Test func siriNamesOnePlaceAndOneNight() throws {
        let plan = try plan(["bibe", "jotr"], at: geminids), row = try #require(plan.recommended)
        let full = NextShowerAnswer.dialog(plan, scope: scope, voiceOnly: false)
        #expect(full.contains(plan.answer(voiceOnly: false)) && full.contains(scope) && full.contains(row.park.shortName))
        let voice = NextShowerAnswer.dialog(plan, voiceOnly: true)
        #expect(voice.hasPrefix(plan.answer(voiceOnly: true)) && !voice.contains("!"))
        let other = try #require(plan.rows.last)
        #expect(!full.contains(other.park.shortName) && !voice.contains(other.park.shortName))
    }
    /// The closure first, then a danger alert only where none stands, as every spoken answer about a park.
    @Test func aClosureComesFirst() throws {
        let road = "Keys View Road closed", heat = "Extreme cold"
        let shut = NextShowerAnswer.dialog(try plan(["jotr"], at: geminids, closures: ["jotr": road], dangers: ["jotr": heat]), scope: scope, voiceOnly: true)
        #expect(shut.hasPrefix("Closure alert: \(road).") && !shut.contains(heat))
        let warned = NextShowerAnswer.dialog(try plan(["jotr"], at: geminids, dangers: ["jotr": heat]), voiceOnly: false)
        #expect(warned.hasPrefix("Safety alert: \(heat)."))
    }
    /// Where no park update covers the place, Siri says closures are not checked, with a screen in view or not; never beside a closure.
    @Test func siriSaysClosuresAreNotChecked() throws {
        let inputs = ScoreInputs(), open = try plan(["jotr"], at: geminids), shut = try plan(["jotr"], at: geminids, closures: ["jotr": "Keys View Road closed"])
        func said(_ plan: ShowerPlan, _ voiceOnly: Bool) -> String {
            NextShowerAnswer.dialog(plan, unchecked: { inputs.uncheckedNote($0.park, closure: $0.closure) }, voiceOnly: voiceOnly)
        }
        for voiceOnly in [true, false] {
            #expect(said(open, voiceOnly).contains(MissingInput.unchecked(busy: false)))
            #expect(!said(shut, voiceOnly).contains(MissingInput.unchecked(busy: false)))
        }
    }
    /// Only White Sands in reach: its closing first, no moment to be there, and never "best".
    @Test func aParkThatClosesEveryNightIsNotRecommended() throws {
        let plan = try plan(["whsa"], at: geminids)
        try #require(plan.recommended == nil && plan.rows.count == 1)
        for voiceOnly in [true, false] {
            let words = NextShowerAnswer.dialog(plan, voiceOnly: voiceOnly)
            #expect(words.hasPrefix("Park closes at night.") && !words.lowercased().contains("best"), "\(words)")
        }
    }
    /// February 2027: no shower within 45 days. The next one's date, which rests on no place, so nothing about places or closures.
    @Test func withNoShowerNearItGivesTheNextOnesDate() throws {
        let plan = try plan(["jotr"], at: try date("2027-02-10T20:00:00Z"), closures: ["jotr": "Keys View Road closed"])
        try #require(plan.state == .quiet)
        for voiceOnly in [true, false] {
            #expect(NextShowerAnswer.dialog(plan, scope: scope, voiceOnly: voiceOnly) == "No notable meteor shower peaks in the next 45 days. Next: April Lyrids on Thu, Apr 22.")
        }
    }
    /// April 2027: the Lyrids peak under a bright Moon. Nowhere to send anyone, and why.
    @Test func withNowhereToGoItSaysWhy() throws {
        let plan = try plan(["jotr", "bibe"], at: try date("2027-04-15T20:00:00Z"))
        try #require(plan.state == .nowhere)
        let words = NextShowerAnswer.dialog(plan, scope: scope, voiceOnly: false)
        #expect(words.hasPrefix("April Lyrids peak on Thu, Apr 22. At best") && words.hasSuffix(scope) && words.contains("Moon"), "\(words)")
    }
    /// Nothing within the radius: the peak's date, then the reason there is no place, with a screen in view or not.
    @Test func withNoPlaceInReachItSaysSo() throws {
        let plan = try plan([], at: geminids)
        for voiceOnly in [true, false] {
            let words = NextShowerAnswer.dialog(plan, scope: PlacesInReach(places: [], origin: "Chicago", radiusMeters: 200*SearchRadius.metersPerMile).scope(voiceOnly: voiceOnly), voiceOnly: voiceOnly)
            #expect(words.hasPrefix("Geminids peak on ") && words.contains("No parks or dark-sky places within") && words.contains("of Chicago, straight-line."), "\(words)")
        }
    }
    @Test func theScopeNamesTheRadiusAndTheStart() throws {
        let jotr = try park("jotr"), radius = 200*SearchRadius.metersPerMile, label = SearchRadius.label(radius)
        #expect(PlacesInReach(places: [jotr], origin: "Chicago", radiusMeters: radius).scope() == "Among places within \(label) of Chicago, straight-line.")
        #expect(PlacesInReach(places: [jotr], origin: "Chicago", radiusMeters: radius).scope(voiceOnly: true) == nil)
        #expect(PlacesInReach(places: [jotr], origin: nil, radiusMeters: radius).scope() == "Among places within \(label) of you, straight-line.")
    }

    // MARK: Which places, and which showers

    /// Siri works from what the app keeps, without its model: the same places in the same order as the Shower page, from the
    /// middle of the country, a border, beside the only park that closes every night, abroad, and from a park.
    @Test(arguments: [("Denver", "CO"), ("Seattle", "WA"), ("Holbrook", "AZ"), ("Chicago", "IL"), ("Munich", "Bavaria"), ("", "")])
    func siriWeighsThePlacesThePageRanks(_ town: (name: String, state: String)) async throws {
        let defaults = isolatedDefaults("siriWeighs-\(town.name)")
        let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: defaults)
        if town.name.isEmpty { model.choose(parkID: "bibe") } else { model.choose(try #require(StartingPlaces.all.first { $0.name == town.name && $0.state == town.state })) }
        await model.catalogReady()
        for miles in [100.0, 200, 500] {
            model.radiusMeters = miles*SearchRadius.metersPerMile
            let siri = try PlacesInReach(snapshot: nil, defaults: defaults), page = model.shortlist(model.placesInReach().places)
            #expect(siri.places.map(\.id) == page.map(\.id), "\(town.name), \(miles) miles")
            #expect(siri.origin == model.originName && siri.radiusMeters == model.radiusMeters)
        }
    }
    /// The choices are the planner's returns, the soonest first, once each, with the codes a saved shortcut keeps.
    @Test func theChoicesAreThePlannersReturns() throws {
        let now = try date("2026-12-21T12:00:00Z"), choices = ShowerQuery.choices(at: now)
        #expect(choices.map(\.id) == ["QUA", "LYR", "ETA", "SDA", "PER", "ORI", "LEO", "GEM"])
        #expect(choices.map(\.id) == ShowerPlanner.returns(at: now).map(\.shower.code) && choices.allSatisfy { !$0.name.isEmpty && !$0.peak.isEmpty })
        #expect(ShowerEntity(try #require(ShowerPlanner.returns(at: now).last), now: now, zone: try park("jotr").timeZone).peak == "Tue, Dec 14, 2027")
    }
    @Test(arguments: [("Geminids", ["GEM"]), ("geminid", ["GEM"]), ("the Perseid meteor shower", ["PER"]), ("Perseids 2027", ["PER"]), ("Lyrids", ["LYR"]),
                      ("Eta Aquariids", ["ETA"]), ("eta", ["ETA"]), ("Southern Delta Aquariids", ["SDA"]), ("Aquariids", ["ETA", "SDA"]), ("Quad", ["QUA"]),
                      ("Ursids", []), ("next", []), ("next meteor shower", []), ("meteor", []), ("", []), ("Joshua Tree", [])])
    func wordsFindTheirShower(_ words: String, _ codes: [String]) throws {
        #expect(ShowerQuery.choices(matching: words, at: try date("2026-12-21T12:00:00Z")).map(\.id) == codes, "\(words)")
    }
    /// A shower the calendar holds but Nyx plans no night for is found by name, so a caller can say so.
    @Test func aWeakShowerIsStillNamed() { #expect(ShowerPlanner.named("Ursids").map(\.code) == ["URS"]) }
    /// Ten is the most an app may offer; an eleventh fails the build.
    @Test func theAppOffersTenShortcuts() {
        #expect(NyxShortcuts.appShortcuts.count == 10)
        #expect(UIImage(systemName: "sparkle") != nil)
    }
    /// The Vision Pro app has no test target: read from source, Siri and the park list ask the shared planner over the 63 parks
    /// through one function, and Siri speaks the shared words.
    @Test func visionProAsksTheSamePlanner() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String { try String(contentsOf: root.appending(path: path), encoding: .utf8) }
        let intent = try #require(try source("NyxVision/Intents/VisionIntents.swift").components(separatedBy: "struct NextMeteorShowerIntent").dropFirst().first?
            .components(separatedBy: "\n}\n").first)
        for part in ["VisionModel.nextShower(among: parks", "alerts: stored", "NextShowerAnswer.dialog(plan", "network: false"] {
            #expect(intent.contains(part), "\(part)")
        }
        let shared = try source("NyxVision/App/VisionModel+Shower.swift")
        for part in [".nextShower(among: parks, now: now", "closures: each { alerts?.closure(for: $0) }", "dangers: each { alerts?.danger(for: $0) }"] {
            #expect(shared.contains(part), "\(part)")
        }
        #expect(try source("NyxVision/App/VisionModel.swift").contains("Self.nextShower(among: parks, now: now"))
        // A row opens its own night at the moment it names, never at one worked out again.
        #expect(try source("NyxVision/App/VisionModel.swift").contains("refresh(resetTime: true, at: row.best)"))
    }

    // MARK: Ask Nyx

    private func lookup(_ ids: [String], at now: Date, others: [Park] = [], closed: Set<String> = [], endangered: Set<String> = [], reach: Bool = true) throws -> NightLookup {
        var lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: others, closed: closed, endangered: endangered)
        if reach { lookup.reach = PlacesInReach(places: try ids.map { try park($0) }, origin: "Chicago", radiusMeters: 200*SearchRadius.metersPerMile) }
        return lookup
    }
    /// The tool's places are the page's rows, in its order, with its nights, scores, rates and best moments.
    @Test func theToolsRecordsAreThePagesRows() throws {
        let ids = ["acad", "bibe", "jotr", "yell", "dena", "whsa", "zion"], plan = try plan(ids, at: geminids)
        let facts = try lookup(ids, at: geminids).showerFacts(place: "any", shower: "next"), rows = facts.dropFirst()
        #expect(rows.compactMap { $0.place?.id } == plan.rows.prefix(NightLookup.showerRows).map(\.id) && rows.count == NightLookup.showerRows)
        for (fact, row) in zip(rows, plan.rows) {
            #expect(fact.night == row.night.id && fact.score == row.night.score.value && fact.band == row.night.score.band.label)
            #expect(fact.text.hasPrefix("\(row.park.shortName); ") && fact.text.contains("\(row.night.score.value)/100") && fact.text.contains(row.meteorLine))
            let moment = try #require(row.bestMoment())
            #expect(fact.detail?.contains(row.rate) == true && fact.text.contains(moment.dropLast()), "\(fact.text)")
            // What the guide may repeat of it passes its own check of every number.
            #expect(OnDeviceGuide.grounded(row.sentence, facts: facts.map(\.text)))
        }
        // First the planner's own words, a record about no one place.
        let first = try #require(facts.first)
        #expect(first.place == nil && first.score == nil && first.text.hasPrefix(plan.headline+".") && first.text.contains("of Chicago, straight-line."))
    }
    /// Where the planner gave points up for meteors, the record says so in its words, and Siri does not.
    @Test func theToolSaysWhyNotTheHigherNight() throws {
        let now = try date("2027-08-05T20:00:00Z"), plan = try plan(TestData.parks.map(\.id), at: now)
        let row = try #require(plan.rows.first { $0.whyThisNight != nil && !$0.park.closesAtNight }), why = try #require(row.whyThisNight)
        let record = try #require(try lookup([row.id], at: now).showerFacts(place: "any", shower: "Perseids").last)
        #expect(record.place?.id == row.id && record.text.contains(why.dropLast()) && record.detail?.contains(why.dropLast()) == true, "\(record.text)")
        #expect(OnDeviceGuide.grounded(why, facts: [record.text]))
        #expect(!NextShowerAnswer.dialog(try self.plan([row.id], at: now), voiceOnly: false).contains("scores higher"))
        let level = try #require(plan.rows.first { $0.whyThisNight == nil && !$0.park.closesAtNight })
        #expect(try lookup([level.id], at: now).showerFacts(place: "any", shower: "Perseids").last?.text.contains("scores higher") == false)
    }
    @Test func aClosureLowersAPlaceAndIsFlagged() throws {
        let ids = ["bibe", "jotr"], open = try #require(try plan(ids, at: geminids).recommended?.id)
        let facts = try lookup(ids, at: geminids, closed: [open]).showerFacts(place: "", shower: "Geminids")
        #expect(facts.dropFirst().compactMap { $0.place?.id } == (try plan(ids, at: geminids, closures: [open: ""])).rows.map(\.id))
        #expect(facts.first?.text.contains(BestNightsInReach.closureNote) == true)
        for fact in facts.dropFirst() { #expect(fact.text.contains(OnDeviceGuide.closureRecord) == (fact.place?.id == open)) }
        let warned = try lookup(["jotr"], at: geminids, endangered: ["jotr"]).showerFacts(place: "Joshua Tree", shower: "next")
        #expect(warned.last?.text.contains(OnDeviceGuide.dangerRecord) == true)
    }
    /// Only a park that closes every night: its record says so and names no moment.
    @Test func theToolNamesNoMomentWhereAParkCloses() throws {
        let facts = try lookup([], at: geminids).showerFacts(place: "White Sands", shower: "next")
        #expect(facts.count == 2 && facts.last?.text.contains(NightGate.line) == true && facts.allSatisfy { !$0.text.lowercased().contains("best") }, "\(facts.map(\.text))")
    }
    /// A named place, a state and a town are each weighed as asked; "any" is no part of "Canyonlands".
    @Test func aQuestionMayNameAPlaceAStateOrATown() throws {
        let asked = try lookup(["jotr"], at: geminids, others: try TestData.catalog())
        func places(_ name: String) -> [String] { asked.showerFacts(place: name, shower: "next").compactMap { $0.place?.id } }
        #expect(places("any") == ["jotr"] && places("Big Bend") == ["bibe"])
        let utah = places("Utah")
        #expect(!utah.isEmpty && utah.allSatisfy { ["arch", "brca", "cany", "care", "zion"].contains($0) })
        let denver = asked.showerFacts(place: "Denver", shower: "next")
        #expect(denver.contains { $0.place?.id == "romo" } && denver.first?.text.contains("straight-line.") == true && !denver.contains { $0.place?.id == "jotr" })
        #expect(asked.showerFacts(place: "Nowhere in particular", shower: "next").map(\.text) == ["No park, dark-sky place or town matched \"Nowhere in particular\"."])
        #expect(asked.showerLookup(place: "any", shower: "next") == "Next meteor shower · places in reach")
        #expect(asked.showerLookup(place: "Denver", shower: "geminids").hasPrefix("Geminids · Denver"))
    }
    /// With no shower near, one record: the next one's date. A shower asked for by name answers however far off, a weak one not at all.
    @Test func theToolSaysWhenThereIsNothingToPlan() throws {
        let asked = try lookup(["jotr"], at: try date("2027-02-10T20:00:00Z"))
        #expect(asked.showerFacts(place: "any", shower: "next").map(\.text) == ["No notable meteor shower peaks in the next 45 days. Next: April Lyrids on Thu, Apr 22."])
        let perseids = asked.showerFacts(place: "any", shower: "Perseids")
        #expect(perseids.first?.text.hasPrefix("Perseids peak on Thu, Aug 12.") == true && perseids.last?.place?.id == "jotr")
        #expect(asked.showerFacts(place: "any", shower: "Ursids").map(\.text) == ["Ursids: not a notable shower, so Nyx plans no night for it."])
    }
    /// Until the places in reach are known, the national parks answer, and the record says which were weighed.
    @Test func withNoReachYetTheNationalParksAnswer() throws {
        let facts = try lookup([], at: geminids, reach: false).showerFacts(place: "any", shower: "next")
        #expect(facts.first?.text.contains("Among the US national parks.") == true)
        #expect(facts.dropFirst().compactMap { $0.place?.id } == (try plan(TestData.parks.map(\.id), at: geminids)).rows.prefix(NightLookup.showerRows).map(\.id))
    }
    /// Short enough for the model's window: about three characters a token, as `OnDeviceGuide.fit` counts without the system.
    @Test func theRecordsStayShort() throws {
        let facts = try lookup(["acad", "bibe", "jotr", "yell", "deva", "zion"], at: geminids).showerFacts(place: "any", shower: "next")
        let length = facts.map(\.text).joined(separator: "\n").count
        #expect(length < 1800, "\(length) characters")
    }
    /// The tool the model calls numbers these same records and notes what was looked up.
    @Test func theToolNumbersItsRecords() async throws {
        let ledger = GuideLedger(firstID: 7, lookup: try lookup(["bibe", "jotr"], at: geminids))
        let output = try await ShowerPlanTool(ledger: ledger).call(arguments: .init(place: "any", shower: "Geminids"))
        #expect(output.hasPrefix("ID 7: Geminids peak on ") && output.contains("\nID 8: ") && ledger.ids == [7, 8, 9])
        #expect(ledger.lookups == ["Geminids · places in reach"])
    }
    /// The app's own reach for the tool is the Shower page's, once it is known.
    @Test func theGuidesReachIsThePages() async throws {
        let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults())
        model.choose(parkID: "bibe")
        await model.catalogReady()
        try #require(await yieldUntil { !model.cachesPending })
        let reach = try #require(model.guideReach)
        #expect(reach.places.map(\.id) == model.shortlist(model.placesInReach().places).map(\.id) && reach.origin == "Big Bend")
    }
}
