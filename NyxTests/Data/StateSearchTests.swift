import CoreSpotlight
import Foundation
import Testing
@testable import Nyx

/// "Park, region or country": a US state's full name finds every place in it, in lists and in Siri's
/// choices, and never becomes one park where an answer takes the first match.
struct StateSearchTests {
    func found(_ query: String) -> [String] { TestData.parks.filter { $0.matches(query) }.map(\.id).sorted() }

    @Test func aStatesNameFindsEveryParkInIt() {
        #expect(found("Arizona") == ["grca", "pefo", "sagu"] && found("arizona ") == found("Arizona") && found("Ariz") == found("Arizona"))
        #expect(found("AZ").contains("grca") && Set(found("AZ")).isSuperset(of: found("Arizona")))
        // A park across states is found by each.
        for (state, ids) in [("Wyoming", ["grte", "yell"]), ("Montana", ["glac", "yell"]), ("Idaho", ["yell"]), ("Nevada", ["deva", "grba"]),
                             ("Tennessee", ["grsm"]), ("North Carolina", ["grsm"]), ("American Samoa", ["npsa"]), ("Virgin Islands", ["viis"])] {
            #expect(found(state) == ids, "\(state): \(found(state))")
        }
        #expect(found("ID,MT,WY") == ["yell"] && found("North Dakota") == ["thro"] && found("Dakota") == ["badl", "thro", "wica"])
        // Every code in the bundled parks has a name, and the name finds the park.
        for park in TestData.parks {
            for code in park.region.split(separator: ",").map(String.init) {
                #expect(USStates.names[code].map { park.matches($0) } == true && park.matches(code), "\(park.id) \(code)")
            }
        }
    }
    /// From the start of a word, never inside one; and Mexico is the country.
    @Test func aStateIsMatchedFromTheStartOfAWord() {
        #expect(found("Kansas").isEmpty && found("Arkansas") == ["hosp"])
        #expect(found("Virginia") == ["neri", "shen"] && found("West Virginia") == ["neri"])
        #expect(found("Mexico").isEmpty && found("New Mexico") == ["cave", "whsa"] && found("NM").contains("whsa"))
    }
    /// The world list's own search follows the same rule for its places in the US, and only for them.
    @Test func catalogPlacesInTheUSFollowTheSameRule() throws {
        let catalog = try TestData.catalog(), english = Locale(identifier: "en")
        for (state, code) in [("Arizona", "AZ"), ("Utah", "UT"), ("Colorado", "CO"), ("New Mexico", "NM"), ("Illinois", "IL")] {
            let inState = Set(catalog.filter { $0.countryCode == "US" && $0.region.split(separator: ",").contains(Substring(code)) }.map(\.id))
            #expect(!inState.isEmpty && inState.isSubset(of: catalog.filter { $0.matches(state) }.map(\.id)), "\(state)")
            #expect(inState.isSubset(of: catalog.filter { PlaceCatalog.Terms($0, locale: english).rank(Park.folded(state)) != nil }.map(\.id)), "\(state)")
        }
        let arkansas = try #require(catalog.first { $0.countryCode == "US" && $0.region == "AR" })
        #expect(!arkansas.matches("Kansas") && PlaceCatalog.Terms(arkansas, locale: english).rank("kansas") == nil)
        #expect(PlaceCatalog.Terms(arkansas, locale: english).rank("arkansas") == 4 && PlaceCatalog.Terms(arkansas, locale: english).rank("ar") != nil)
        // A region abroad is never read as a state's code, and is still found anywhere in its name.
        #expect(catalog.allSatisfy { $0.countryCode == "US" || $0.searchStates.isEmpty })
        let abroad = try #require(catalog.first { $0.region == "Andalusia" })
        #expect(abroad.matches("Andalusia") && abroad.matches("dalus"))
    }
    /// Ask Nyx takes the first match as the one place meant, so there a state is no park.
    @Test func askNyxNeverTakesAStateForAPark() throws {
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: Date(timeIntervalSince1970: 1_791_403_200), others: try TestData.catalog())
        for state in ["Arizona", "Wyoming", "Montana", "Utah", "Maine", "Kansas", "North Carolina"] { #expect(lookup.park(named: state) == nil, "\(state)") }
        #expect(lookup.park(named: "Yellowstone")?.id == "yell" && lookup.park(named: "smokies")?.id == "grsm")
        #expect(lookup.park(named: "American Samoa")?.id == "npsa" && lookup.park(named: "Virgin Islands")?.id == "viis")
    }
    /// Every state's name and code is a state, never one place: "Montana" was Montaña de Comayagua in Honduras,
    /// "Georgia" Georgian Bay, "UT" Utría, and "Maryland" is a park in Australia's exact short name. The two
    /// territories are a park's own name.
    @Test func noStatesNameOrCodeIsOnePlace() throws {
        let catalog = try TestData.catalog(), now = Date(timeIntervalSince1970: 1_791_403_200)
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: catalog)
        let own = ["American Samoa": "npsa", "Virgin Islands": "viis"]
        for (code, state) in USStates.names {
            #expect(lookup.park(named: state)?.id == own[state], "\(state)")
            #expect(lookup.park(named: code)?.id == nil && lookup.park(named: code.lowercased())?.id == nil, "\(code)")
        }
        // Typed in full, or as a name that is no state's, the place abroad still answers.
        let maryland = try #require(lookup.park(named: "Maryland National Park"))
        #expect(maryland.countryCode == "AU" && maryland.shortName == "Maryland")
        #expect(lookup.park(named: "Montaña de Comayagua")?.countryCode == "HN" && lookup.park(named: "Georgian Bay")?.countryCode == "CA")
        // The person's own spot keeps its name.
        let spot = Park(id: "pin:1", nps: nil, name: "Montana", countryCode: "US", region: "", kind: .custom, curated: false,
                        latitude: 47, longitude: -110, timeZoneID: "America/Denver", darkSkyDesignated: false, bortleEstimate: 3, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
        let mine = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: [spot]+catalog)
        #expect(mine.park(named: "montana")?.id == "pin:1" && mine.origin(named: "Montana")?.label == "Montana" && mine.inState(named: "Montana").isEmpty)
    }
    /// Asked about a state, Ask Nyx's tools offer the places in it rather than claim there is nothing.
    @Test func askNyxOffersTheParksInAState() throws {
        let now = Date(timeIntervalSince1970: 1_791_403_200), catalog = try TestData.catalog()
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: catalog)
        func ids(_ facts: [GuideFact]) -> [String] { facts.compactMap { $0.place?.id } }
        let best = lookup.bestNightFacts(park: "Montana", from: "tonight", nights: 30)
        #expect(ids(best).sorted() == ["glac", "yell"])
        // Each is that park's own best night, word for word, and the better comes first.
        for fact in best { #expect(fact.text == lookup.bestNightFacts(park: try #require(fact.place).name, from: "tonight", nights: 30).first?.text) }
        #expect(best.compactMap(\.score) == best.compactMap(\.score).sorted(by: >))
        #expect(ids(lookup.whatsUpFacts(park: "Montana", on: "2026-10-09")).sorted() == ["glac", "yell"])
        let near = lookup.parksNearFacts(park: "Montana", radius: 200, system: .miles)
        #expect(ids(near).sorted() == ["glac", "yell"] && !near.contains { $0.text.contains("straight-line") || $0.text.contains("Bulgaria") })
        #expect(lookup.parksNearLookup(park: "Montana", radius: 200, system: .miles) == lookup.whatsUpLookup(park: "Montana", on: "tonight"))
        // A park that closes every night comes last and says so, whatever its score.
        let arizona = lookup.bestNightFacts(park: "Arizona", from: "tonight", nights: 30)
        #expect(Set(ids(arizona)) == ["grca", "pefo", "sagu"] && ids(arizona).last == "pefo" && arizona.last?.text.contains(NightGate.line) == true)
        // A closure counts against its park where best nights are compared, as Siri's best night does.
        let closed = Set(ids(best).prefix(1)), shut = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: catalog, closed: closed)
        let gap = (best.first?.score ?? 0)-(best.last?.score ?? 0)
        #expect(ids(shut.bestNightFacts(park: "Montana", from: "tonight", nights: 30)).last.map(closed.contains) == (gap < NightPlanner.closurePenalty))
        // With no national park, the state's dark-sky places; with no place at all, that nothing matched.
        let pennsylvania = lookup.bestNightFacts(park: "Pennsylvania", from: "tonight", nights: 5)
        #expect(!pennsylvania.isEmpty && pennsylvania.allSatisfy { $0.place?.countryCode == "US" && $0.place?.region == "PA" })
        #expect(lookup.bestNightFacts(park: "Kansas", from: "tonight", nights: 5).map(\.text) == [NightLookup.noMatch("Kansas")])
        // Hawaii is both its parks, not only the one named for it; a code in capitals is its state, and "me" is no Maine.
        #expect(lookup.inState(named: "Hawaii").map(\.id).sorted() == ["hale", "havo"])
        #expect(lookup.inState(named: "ME").map(\.id).contains("acad") && lookup.inState(named: "me").isEmpty && lookup.inState(named: "Glacier").isEmpty)
        #expect(lookup.whatsUpFacts(park: "me", on: "tonight").map(\.text) == [NightLookup.noMatch("me")])
    }
    /// Where only one of a state's national parks is open at night, its other dark-sky places are offered too:
    /// Idaho is not only Yellowstone. Where several are open, or the state has no other place, nothing changes.
    @Test func aStateWithOneParkOffersItsOtherPlacesToo() throws {
        let catalog = try TestData.catalog(language: "en"), now = Date(timeIntervalSince1970: 1_791_403_200)
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: catalog)
        for (state, code, park) in [("Idaho", "ID", "yell"), ("Arkansas", "AR", "hosp"), ("Indiana", "IN", "indu"), ("Maine", "ME", "acad"),
                                    ("Michigan", "MI", "isro"), ("Tennessee", "TN", "grsm"), ("Virginia", "VA", "shen")] {
            let there = catalog.filter { $0.countryCode == "US" && $0.region.split(separator: ",").contains(Substring(code)) }.map(\.id)
            #expect(!there.isEmpty && Set(lookup.inState(named: state).map(\.id)) == Set(there+[park]), "\(state)")
        }
        let idaho = lookup.bestNightFacts(park: "Idaho", from: "tonight", nights: 30), names = idaho.compactMap { $0.place?.name }
        #expect(names.contains("Central Idaho Dark Sky Reserve") && names.contains { $0.hasPrefix("Craters of the Moon") } && names.contains { $0.hasPrefix("Yellowstone") })
        // One ranking, best first, as everywhere.
        let planner = NightPlanner(forecasts: [:])
        let bests = lookup.inState(named: "Idaho").compactMap { planner.bestNights([$0], from: now, count: 30, now: now, limit: 1).first }
        #expect(idaho.compactMap { $0.place?.id } == NightPlanner.ranked(bests).map(\.park.id))
        // New Mexico has two parks, but White Sands closes every night: everything is offered, and it comes last.
        let newMexico = lookup.inState(named: "New Mexico"), ranked = lookup.bestNightFacts(park: "New Mexico", from: "tonight", nights: 30, limit: newMexico.count)
        #expect(Set(newMexico.map(\.id)).isSuperset(of: ["cave", "whsa", "wd:Q732463"]) && ranked.count == newMexico.count)
        #expect(ranked.last?.place?.id == "whsa" && ranked.last?.text.contains(NightGate.line) == true && ranked.filter { $0.place?.closesAtNight == true }.count == 1)
        #expect(lookup.inState(named: "Utah").count == 5 && lookup.inState(named: "Utah").allSatisfy { !$0.isCatalogPlace })
        #expect(lookup.inState(named: "Kentucky").map(\.id) == ["maca"])
    }
    /// A whole name comes before a town that only begins with it: a saved spot's first of all, then a place's.
    @Test func aWholeNameComesBeforeATownThatBeginsWithIt() throws {
        func spot(_ name: String) -> Park {
            Park(id: "pin:"+name.lowercased(), nps: nil, name: name, countryCode: "US", region: "CO", kind: .custom, curated: false,
                 latitude: 39, longitude: -105, timeZoneID: "America/Denver", darkSkyDesignated: false, bortleEstimate: 3, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
        }
        let now = Date(timeIntervalSince1970: 1_791_403_200), catalog = try TestData.catalog(language: "en")
        let bare = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: catalog)
        let mine = NightLookup(parks: TestData.parks, forecasts: [:], now: now, others: [spot("Cabin"), spot("Home"), spot("Denver")]+catalog)
        // Without the spots the towns are what begins with the words, so the spots are what changes the answer.
        #expect(bare.origin(named: "Cabin")?.label.hasPrefix("Cabinda") == true && bare.origin(named: "Home")?.label.hasPrefix("Homestead") == true)
        for name in ["Cabin", "home", "Denver"] { #expect(mine.origin(named: name)?.latitude == 39 && mine.origin(named: name)?.label.lowercased() == name.lowercased(), "\(name)") }
        let kruger = try #require(catalog.first { $0.id == "wd:Q24451" })
        #expect(bare.origin(named: "Kruger")?.latitude == kruger.latitude && bare.origin(named: "Krugersdorp")?.label.hasPrefix("Krugersdorp") == true)
        // A park by another whole name it goes by, before a town that shares it; not by part of one.
        let island = try #require(TestData.parks.first { $0.id == "viis" })
        #expect(bare.origin(named: "St. John")?.latitude == island.latitude && bare.origin(named: "st john")?.latitude == island.latitude)
        #expect(bare.origin(named: "Saint John")?.latitude != island.latitude)
        #expect(bare.origin(named: "St. Louis")?.label.contains("Louis") == true)
        // A town's own whole name, and a beginning no place has, are the town's as before.
        #expect(bare.origin(named: "Denver")?.label == "Denver, CO" && bare.origin(named: "Denver, CO")?.label == "Denver, CO" && mine.origin(named: "Denver, CO")?.label == "Denver, CO")
        #expect(StartingPlaces.match("Denver, CO")?.whole == true && StartingPlaces.match("Krugers")?.whole == false)
    }
    /// The capital however it is typed, for Ask Nyx, the starting-point picker and Save a spot; "LA" stays Louisiana's code.
    @Test func theCapitalIsFoundHoweverItIsTyped() throws {
        for typed in ["Washington, D.C.", "Washington D.C.", "washington dc", "Washington, DC", "Washington, District of Columbia"] {
            #expect(StartingPlaces.named(typed)?.label == "Washington, DC" && StartingPlaces.search(typed).first?.label == "Washington, DC", "\(typed)")
        }
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: Date(timeIntervalSince1970: 1_791_403_200), others: try TestData.catalog())
        for typed in ["DC", "dc", "D.C.", "Washington, D.C."] { #expect(lookup.origin(named: typed)?.label == "Washington, DC", "\(typed)") }
        // "d c" is inside "Grand Canyon": the letters are never a park.
        #expect(lookup.park(named: "D.C.") == nil && lookup.park(named: "DC") == nil && lookup.origin(named: "LA")?.label == nil)
    }
    /// "Parks near" a state or its code is never measured from a town elsewhere (Montana, Bulgaria; Virginia, South
    /// Africa; "CA" as Cairo). New York, Washington and DC are the cities people mean; the territories are parks.
    @Test func aStateIsNoStartingPointButItsCityIs() throws {
        let lookup = NightLookup(parks: TestData.parks, forecasts: [:], now: Date(timeIntervalSince1970: 1_791_403_200), others: try TestData.catalog())
        let kept = ["New York": "New York, NY", "Washington": "Washington, DC", "District of Columbia": "Washington, DC", "DC": "Washington, DC", "American Samoa": "American Samoa", "Virgin Islands": "Virgin Islands"]
        for (code, state) in USStates.names {
            #expect(lookup.origin(named: state)?.label == kept[state], "\(state)")
            #expect(lookup.origin(named: code)?.label == kept[code], "\(code)")
        }
        #expect(lookup.origin(named: "Denver, CO")?.label == "Denver, CO" && lookup.origin(named: "Kansas City")?.label.hasPrefix("Kansas City") == true)
    }
    /// Spotlight finds a park by its state's full name, as every list does; a region abroad is never a state's code.
    @Test func spotlightKnowsAStatesFullName() throws {
        func keywords(_ place: Park) -> [String] { ParkEntity(place).attributeSet.keywords ?? [] }
        let canyon = keywords(try park("grca")), yellowstone = keywords(try park("yell"))
        #expect(canyon.contains("Arizona") && canyon.contains("AZ"))
        #expect(Set(yellowstone).isSuperset(of: ["Idaho", "Montana", "Wyoming"]))
        for park in TestData.parks { #expect(Set(keywords(park)).isSuperset(of: USStates.fullNames(park.region)) && !USStates.fullNames(park.region).isEmpty, "\(park.id)") }
        let catalog = try TestData.catalog(), names = Set(USStates.names.values)
        let utah = try #require(catalog.first { $0.countryCode == "US" && $0.region == "UT" })
        #expect(keywords(utah).contains("Utah"))
        // "CA" is Canada's code here and "NT" no state's: a place abroad, and a saved spot, gain no state.
        func elsewhere(_ id: String, _ country: String, _ region: String) -> Park {
            Park(id: id, nps: nil, name: "Somewhere", countryCode: country, region: region, kind: .darkSkyPark, curated: false,
                 latitude: 10, longitude: 10, timeZoneID: "GMT", darkSkyDesignated: true, bortleEstimate: 2, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
        }
        #expect(names.isDisjoint(with: keywords(elsewhere("wd:Q1", "AU", "WA"))) && names.isDisjoint(with: keywords(elsewhere("pin:1", "AU", "WA"))))
        #expect(catalog.filter { $0.countryCode != "US" }.prefix(400).allSatisfy { names.isDisjoint(with: keywords($0)) })
        // Nothing is said twice.
        #expect(Set(yellowstone).count == yellowstone.count)
    }
    /// Siri and Shortcuts are offered every park in the state to choose from.
    @Test func siriOffersEveryParkInTheState() async throws {
        let offered = try await ParkQuery().entities(matching: "Arizona").map(\.id)
        #expect(Set(offered).isSuperset(of: ["grca", "pefo", "sagu"]))
        #expect(try await ParkQuery().entities(matching: "Kansas").allSatisfy { !["hosp"].contains($0.id) })
    }
    /// The two territories added to the table change no label: no bundled town or catalogue place writes them as a US region.
    @Test func theTerritoriesChangeNoLabel() throws {
        #expect(!(StartingPlaces.all+StartingPlaces.nearbyOnly).contains { $0.countryCode == "US" && ["AS", "VI"].contains($0.state) })
        #expect(try !TestData.catalog().contains { $0.countryCode == "US" && ["AS", "VI"].contains($0.region) })
        #expect(StartingPlaces.regionName(countryCode: "US", region: "AZ") == "Arizona" && StartingPlaces.stateNames == USStates.names)
    }
}
