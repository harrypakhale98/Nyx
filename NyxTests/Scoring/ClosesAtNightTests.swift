import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Nyx

/// Parks that close to the public every night (`Place.closesAtNight`: Petrified Forest and White Sands).
/// The sky there is as dark, so the score stands; but such a park is never Nyx's answer to "where should
/// I go tonight", and it says so beside its score before anything else. Every rule is checked twice on
/// the same night, with the park's fact and without it, so each test fails if its rule is taken out.
@MainActor struct ClosesAtNightTests {
    static let ids = ["pefo", "whsa"]
    /// The evening of a new Moon (2027-01-07), seen from the afternoon before it: a forecast night.
    let now = Date(timeIntervalSince1970: 1_799_269_200) // 2027-01-06 21:00 UTC
    /// The same park as if it stayed open at night.
    func open(_ park: Park) -> Park { var park = park; park.closesAtNight = false; return park }
    func night(_ park: Park, _ score: Int, day: Int = 1, clouds: Double? = 24, limit: ScoreLimit? = nil) -> Night {
        let sky = AstronomyEngine().conditions(for: park, on: park.date(park.currentNight(at: now), addingDays: day))
        return Night(park: park, sky: sky, score: DarknessScore(value: score, moonPoints: 30, cloudPoints: clouds, bortlePoints: 16, lengthPoints: 10, limit: limit),
                     cloudCover: clouds == nil ? nil : 4, forecastUpdated: clouds == nil ? nil : now)
    }
    /// A score in full: its value, its parts and the cap that holds it.
    func parts(_ score: DarknessScore) -> [Double?] {
        [Double(score.value), score.moonPoints, score.cloudPoints, score.bortlePoints, score.lengthPoints, score.cloudUsed, score.limit.map { Double($0.cap) }]
    }
    /// A clear hourly forecast made now.
    var clear: Forecast {
        let start = (now.timeIntervalSince1970/3600).rounded(.down)*3600
        return Forecast(updated: now, times: (0..<72).map { start+Double($0)*3600 }, clouds: Array(repeating: 0, count: 72))
    }
    func clearNight(_ park: Park) -> Night {
        NightPlanner(forecasts: [park.id: clear]).night(park, on: park.currentNight(at: now), now: now)
    }

    // MARK: The fact

    /// Exactly two parks, each with no viewing spot, from the rules `night-access.json` flags as the whole
    /// park's. Gateway Arch is open until 11 p.m.; the others' night rules close one road or area.
    @Test func onlyTheTwoParksThatCloseEveryNightCarryIt() throws {
        #expect(TestData.parks.filter(\.closesAtNight).map(\.id).sorted() == Self.ids)
        for id in Self.ids { #expect(try park(id).viewingSpots.isEmpty && park(id).noViewingSpot == "No viewing spot listed. Ask a ranger about evening programs.") }
        for id in ["jeff", "grsm", "sagu", "acad", "bisc"] { #expect(try !park(id).closesAtNight && park(id).noViewingSpot != "No viewing spot listed. Ask a ranger about evening programs.") }
        let url = try #require(Bundle.main.url(forResource: "night-access", withExtension: "json"))
        let file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let rules = try #require(file["parks"] as? [String: [[String: Any]]])
        #expect(rules.filter { $0.value.contains { $0["wholePark"] as? Bool == true } }.keys.sorted() == Self.ids)
        // Both rules' titles in the After dark panel are the line beside the score, word for word.
        for id in Self.ids { #expect(rules[id]?.filter { $0["wholePark"] as? Bool == true }.map { $0["title"] as? String } == ["Park closes at night"]) }
    }
    /// A snapshot from a build before the fact still reads, as a park open at night; one written now keeps it.
    @Test func anOlderSnapshotStillDecodes() throws {
        let snapshot = SavedSkySnapshot(parks: [try park("whsa"), try park("jotr")], forecasts: [:])
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(SavedSkySnapshot.self, from: data).parks.map(\.closesAtNight) == [true, false])
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var parks = try #require(object["parks"] as? [[String: Any]])
        // Written only where it is true, so every other park's record is as before.
        #expect(parks.map { $0["closesAtNight"] != nil } == [true, false])
        parks[0]["closesAtNight"] = nil
        object["parks"] = parks
        let old = try JSONDecoder().decode(SavedSkySnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.parks.map(\.id) == ["whsa", "jotr"] && !old.parks[0].closesAtNight)
        // A value a later build might write another way is no reason to lose the park.
        parks[0]["closesAtNight"] = "nightly"
        object["parks"] = parks
        #expect(try JSONDecoder().decode(SavedSkySnapshot.self, from: JSONSerialization.data(withJSONObject: object)).parks.map(\.id) == ["whsa", "jotr"])
    }

    // MARK: Ranking

    /// After every open place whatever the scores, in both `better`s: before the cloud rule and a closure's ten points.
    @Test func itComesAfterEveryOpenPlace() throws {
        let jotr = try park("jotr")
        for id in Self.ids {
            let gate = try park(id), shut = night(gate, 97), unlocked = night(open(gate), 97), poor = night(jotr, 12), cloudless = night(jotr, 60, clouds: nil)
            for place in [poor, cloudless] {
                #expect(NightPlanner.better(place, shut) && !NightPlanner.better(shut, place))
                #expect(NightPlanner.better(place, shut, closures: ["jotr": "Park road closed"]) && !NightPlanner.better(shut, place, closures: ["jotr": "Park road closed"]))
                #expect(NightPlanner.better(unlocked, place) && NightPlanner.better(unlocked, place, closures: [:]))
            }
            #expect(BestNightsInReach.make([[shut], [poor]]).rows.map(\.id) == ["jotr", id] && BestNightsInReach.make([[unlocked], [poor]]).rows.map(\.id) == [id, "jotr"])
            // The map says the closing only where such a park is the darkest it can name.
            #expect(TonightMap(nights: [shut]).summary.contains("Park closes at night.") && !TonightMap(nights: [shut, poor]).summary.contains("closes at night"))
            #expect(TonightMap(nights: [shut, poor]).darkest.map(\.id) == ["jotr", id] && WidgetSelection.ordered([shut, poor]).map(\.park.id) == ["jotr", id])
        }
        // Still one strict order, whatever order the nights come in.
        let all = try [night(park("pefo"), 97), night(park("whsa"), 97), night(park("whsa"), 88, clouds: nil), night(jotr, 12), night(jotr, 97, clouds: nil), night(park("deva"), 80)]
        let order = NightPlanner.ranked(all).map { "\($0.park.id) \($0.score.value)" }
        #expect(order.suffix(3).allSatisfy { $0.hasPrefix("pefo") || $0.hasPrefix("whsa") } && order.last == "whsa 88")
        for turn in all.indices { #expect(NightPlanner.ranked(Array(all[turn...]+all[..<turn])).map { "\($0.park.id) \($0.score.value)" } == order) }
    }
    /// Where only such parks are saved there is still an answer: the darker of them, with its line.
    @Test func onlySuchParksStillHaveABest() throws {
        let pefo = night(try park("pefo"), 80), whsa = night(try park("whsa"), 84)
        #expect(NightPlanner.best([pefo, whsa])?.park.id == "whsa")
        #expect(AccessLine.lines(whsa.park, closure: nil).first == .closesAtNight)
    }
    /// Inside one such park nothing moves: the same scores, the same order, the same best night.
    @Test func itsOwnNightsAreUnchanged() throws {
        for id in Self.ids {
            let gate = try park(id), planner = NightPlanner(forecasts: [id: clear])
            let shut = planner.nights(gate, from: now, count: NightPlanner.horizon, now: now), unlocked = planner.nights(open(gate), from: now, count: NightPlanner.horizon, now: now)
            #expect(shut.map { parts($0.score) } == unlocked.map { parts($0.score) })
            #expect(NightPlanner.ranked(shut).map(\.id) == NightPlanner.ranked(unlocked).map(\.id) && NightPlanner.best(shut)?.id == NightPlanner.best(unlocked)?.id)
            for pair in zip(shut, unlocked) { #expect(NightVerdict.darker(than: pair.0, among: shut)?.id == NightVerdict.darker(than: pair.1, among: unlocked)?.id) }
            #expect(planner.month(gate, at: now).best == planner.month(open(gate), at: now).best)
        }
    }
    /// Never named as the better place to go: the capsule under Tonight, a going night's alternative, or
    /// the dark sky that would hide the pointer to somewhere open.
    @Test func itIsNeverThePlaceToGoInstead() throws {
        let whsa = try park("whsa"), pefo = try park("pefo"), here = night(pefo, 40)
        #expect(NightVerdict.darkerAhead(than: here, here: [here], across: [[here], [night(whsa, 90, day: 2)]], closures: [:]) == nil)
        #expect(NightVerdict.darkerAhead(than: here, here: [here], across: [[here], [night(open(whsa), 90, day: 2)]], closures: [:])?.park.id == "whsa")
        let kept = night(try park("jotr"), 48)
        #expect(GoingCheck.alternative(to: kept, sameplace: [], nearby: [(night: night(whsa, 90), meters: 90_000, closed: false)]) == nil)
        #expect(GoingCheck.alternative(to: kept, sameplace: [], nearby: [(night: night(open(whsa), 90), meters: 90_000, closed: false)])?.night.park.id == "whsa")
        let cuva = try park("cuva")
        #expect(DarkerSky.darkestInReach([whsa, cuva]) == cuva.bortleEstimate && DarkerSky.darkestInReach([open(whsa), cuva]) == whsa.bortleEstimate)
        #expect(DarkerSky.darkestInReach([whsa]) == nil)
    }
    /// From Las Cruces at 100 miles White Sands is the only park in reach. Tonight names no "Darker on…" there and
    /// Plan does not call it "The best night"; its own page, where the person asked about it, still names its darker night.
    @Test func itsNightsAreNeverRecommendedUnasked() throws {
        let town = try #require(StartingPlaces.named("Las Cruces, NM")), whsa = try park("whsa")
        #expect(TestData.parks.filter { $0.distanceMeters(latitude: town.latitude, longitude: town.longitude) <= 160_934 }.map(\.id) == ["whsa"])
        let shut = [night(whsa, 60), night(whsa, 97, day: 5)], unlocked = [night(open(whsa), 60), night(open(whsa), 97, day: 5)]
        #expect(NightVerdict.darkerAhead(than: shut[0], here: shut, across: [shut], closures: [:]) == nil)
        #expect(NightVerdict.darkerAhead(than: unlocked[0], here: unlocked, across: [unlocked], closures: [:])?.id == unlocked[1].id)
        #expect(NightVerdict.darker(than: shut[0], among: shut)?.id == shut[1].id)
        // Plan still leads with it, so its score and "Park closes at night" are seen, without the words.
        let lead = try #require(BestNightsInReach.make([shut]).best)
        #expect(lead.id == shut[1].id && !BestNightsInReach.isRecommended(lead) && BestNightsInReach.isRecommended(unlocked[1]))
        // With any open place in reach that place is the answer, so nothing open is ever held back by this.
        #expect(NightPlanner.best([shut[1], night(try park("cave"), 12)])?.park.id == "cave")
    }
    /// Plan's best night is heard as sentences: never "night., Closure alert", and "The best night" only where it is one.
    @Test func thePlanHeroIsHeardAsSentences() throws {
        let whsa = night(try park("whsa"), 80), cave = night(try park("cave"), 70)
        let shut = BestNightHero.spoken(whsa, closure: "Dunes Drive closed", reason: "Moon-free through all of true darkness")
        #expect(shut.contains("Park closes at night. Closure alert: Dunes Drive closed. Moon-free") && !shut.contains(".,") && !shut.contains("The best night"))
        let best = BestNightHero.spoken(cave, closure: nil)
        #expect(best.hasPrefix("The best night. Carlsbad Caverns. ") && best.contains("70, Good") && !best.contains("Closure"))
    }
    /// The week across the parks in reach (wide windows) rings a night at an open park, however low its score; with
    /// none, nothing is ringed, called the best, or named in the key.
    @Test func theWeekAcrossParksRingsNoNightThere() throws {
        let whsa = try park("whsa"), cave = try park("cave")
        func week(_ park: Park, _ score: Int) -> [Night] { (0..<WeekAcrossParks.nights).map { night(park, score+$0, day: $0) } }
        let alone = WeekAcrossParks.make([week(whsa, 80)]), unlocked = WeekAcrossParks.make([week(open(whsa), 80)])
        #expect(alone.best == nil && alone.rows.count == 1 && unlocked.best != nil)
        #expect(alone.legend == NightMark.weekLegend(alone.rows.flatMap(\.nights), ringed: false) && alone.legend != unlocked.legend)
        // A cloud in place of a score is explained, and only where one is drawn.
        let cloudy = WeekAcrossParks.make([week(cave, 20).map { Night(park: $0.park, sky: $0.sky, score: $0.score, cloudCover: 90, forecastUpdated: now) }])
        #expect(!unlocked.legend.contains("overcast") && cloudy.legend.hasSuffix("A cloud marks an overcast night."))
        let both = WeekAcrossParks.make([week(whsa, 80), week(cave, 20)])
        let best = try #require(both.best)
        #expect(both.rows[best.row].park.id == "cave" && both.legend == NightMark.weekLegend(both.rows.flatMap(\.nights), ringed: true))
    }
    /// The Geminids' peak of December 2026, with the Moon down: Tonight offers it at its answer's own park, never there.
    @Test func noShowerIsOfferedThere() throws {
        let whsa = try park("whsa"), eve = Date(timeIntervalSince1970: 1_797_192_000) // 2026-12-13 20:00 UTC
        func event(_ park: Park) -> TonightReach.Event? {
            let nights = (0..<4).map { NightPlanner(forecasts: [:]).night(park, on: park.date(park.currentNight(at: eve), addingDays: $0), now: eve) }
            return TonightReach.upcomingEvent(park, nights: nights) { WhatsUp.Events(park: $0.park, sky: $0.sky) }
        }
        #expect(event(open(whsa)) != nil)
        #expect(event(whsa) == nil)
    }
    /// "Find the best night" with no place named and only such parks saved: the day, the place, the score and that the
    /// park closes, and no "best", spoken or on the card. Named by the person, the answer is as for any park.
    @Test func siriNamesNoBestNightThere() throws {
        let parks = try Self.ids.map(park), planner = NightPlanner(forecasts: [:])
        let shut = try #require(BestNightSearch.answer(parks: parks, planner: planner, from: now, nights: 30, now: now))
        #expect(!BestNightSearch.recommends(shut, named: false) && BestNightSearch.recommends(shut, named: true))
        let best = String(localized: "The best of the next \(shut.count) nights: \(shut.best.park.programDate(shut.best.park.isoDay(shut.best.id))) at")
        for voiceOnly in [true, false] {
            let said = BestNightSearch.dialog(shut, voiceOnly: voiceOnly, named: false)
            #expect(said.contains(NightGate.line) && said.contains(shut.best.park.shortName) && said.contains("\(shut.best.score.value)"))
            #expect(said == BestNightSearch.dialog(shut, voiceOnly: true, named: false) && !said.contains(best))
            #expect(BestNightSearch.dialog(shut, voiceOnly: voiceOnly, named: true).contains(best) == !voiceOnly)
        }
        // One open park among them leads, and is called the best.
        let mixed = try #require(BestNightSearch.answer(parks: parks + [park("cave")], planner: planner, from: now, nights: 30, now: now))
        #expect(mixed.best.park.id == "cave" && BestNightSearch.recommends(mixed, named: false))
        func card(_ recommended: Bool) -> Double {
            UIHostingController(rootView: BestNightSnippetView(night: shut.best, rank: 0, total: 1, nights: shut.count, recommended: recommended)).sizeThatFits(in: CGSize(width: 362, height: CGFloat.greatestFiniteMagnitude)).height
        }
        #expect(card(false) < card(true))
    }
    /// "With the lights out" from Phoenix at 200 miles: Grand Canyon, not the nearer Petrified Forest, as
    /// dark. From Las Cruces at 100 miles White Sands is the only park, so nothing is drawn.
    @Test func itIsNeverTheSkyWithTheLightsOut() throws {
        func dark(_ parks: [Park], from town: String, miles: Double) throws -> String? {
            let town = try #require(StartingPlaces.named(town))
            let reach = parks.filter { $0.distanceMeters(latitude: town.latitude, longitude: town.longitude) <= miles*1609.344 }
            return LightsOut.darkest(reach, latitude: town.latitude, longitude: town.longitude, homeClass: 8)?.place.id
        }
        let unlocked = TestData.parks.map(open)
        #expect(try dark(TestData.parks, from: "Phoenix, AZ", miles: 200) == "grca" && dark(unlocked, from: "Phoenix, AZ", miles: 200) == "pefo")
        #expect(try dark(TestData.parks, from: "Las Cruces, NM", miles: 100) == nil && dark(unlocked, from: "Las Cruces, NM", miles: 100) == "whsa")
    }
    /// "The darkest place in reach has a Bortle 5 sky" is not said where a darker park closes at night:
    /// Casa Grande at 200 miles reaches Petrified Forest (Bortle 2). At 100 miles it does not, and the line stands.
    @Test func theDarkestInReachIsNotSaidOverADarkerSuchPark() throws {
        let town = try #require(StartingPlaces.named("Casa Grande, AZ")), casaGrande = (latitude: town.latitude, longitude: town.longitude)
        for (miles, closing) in [(200.0, 2), (100, nil)] as [(Double, Int?)] {
            let meters = miles*1609.344
            let reach = TestData.parks.filter { $0.distanceMeters(latitude: casaGrande.latitude, longitude: casaGrande.longitude) <= meters }
            #expect(DarkerSky.darkestInReach(reach) == 5 && DarkerSky.closingInReach(TestData.parks, from: casaGrande, meters: meters) == closing)
            // With the bundled light map and parks, as Tonight, Assistive Access and Ask Nyx call it.
            let offer = try #require(DarkerSky.offer(from: casaGrande, radiusMeters: meters, darkestInReach: DarkerSky.darkestInReach(reach)))
            #expect(offer.closingInReach == closing && DarkerSky.comparison(offer) == (closing == nil ? "The darkest place in reach has a Bortle 5 sky." : nil))
            // Every other line stands without it.
            #expect(DarkerSky.headline(offer).hasPrefix("The nearest dark sky is ") && DarkerSky.skyLine(offer).contains("Bortle \(offer.area.bortle)"))
            #expect(!DarkerSky.record(offer, from: "Casa Grande", system: .miles).contains("place in reach"))
        }
        // As dark, or brighter: the sentence is true and stays.
        let area = try #require(DarkerSky.offer(from: casaGrande, radiusMeters: 160_000, darkestInReach: 5)).area
        for closing in [5, 6] { #expect(DarkerSky.comparison(DarkerSky.Offer(area: area, bearing: 0, darkestInReach: 5, closingInReach: closing)) != nil) }
        #expect(DarkerSky.comparison(DarkerSky.Offer(area: area, bearing: 0, darkestInReach: nil, closingInReach: 2)) == nil)
    }
    @Test func itIsLeftOutOfTrips() throws {
        let parks = try Self.ids.map(park)
        #expect(TripPlanner.candidates(parks, latitude: 33, longitude: -107, radiusMeters: 2_000_000).isEmpty)
        #expect(TripPlanner.candidates(parks.map(open), latitude: 33, longitude: -107, radiusMeters: 2_000_000).map(\.id) == Self.ids)
    }

    // MARK: Reminders and Smart Stacks

    @Test func itGetsNoReminder() throws {
        let scheduler = NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
        for id in Self.ids {
            let gate = try park(id)
            #expect(scheduler.plans(nights: [night(gate, 97)], now: now).isEmpty && !NotificationScheduler.worthAReminder(night(gate, 97)))
            #expect(scheduler.plans(nights: [night(open(gate), 97)], now: now).map(\.parkID) == [id])
        }
        // The Geminids' peak, 2026: a shower at White Sands takes no reminder, and never another park's.
        let whsa = try park("whsa"), jotr = try park("jotr"), morning = try date("2026-12-13 08:00", park: whsa)
        func peak(_ park: Park) -> Night {
            NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.evening(morning)), forecast: nil, detail: nil, now: morning)
        }
        #expect(scheduler.showerPlans(nights: [peak(open(whsa))], now: morning, delivered: []).map(\.parkID) == ["whsa"])
        #expect(scheduler.showerPlans(nights: [peak(whsa)], now: morning, delivered: []).isEmpty)
        #expect(scheduler.showerPlans(nights: [peak(whsa), peak(jotr)], now: morning, delivered: [], closures: ["jotr": "Park Boulevard closed"]).map(\.parkID) == ["jotr"])
    }
    /// A night kept there with "I'm going" (a permit, an evening program) still gets both of its own
    /// reminders, the time to leave and the news that the sky has changed, each saying the closing first.
    @Test func aNightKeptThereKeepsItsOwnReminders() async throws {
        for id in Self.ids {
            let gate = try park(id), evening = gate.date(gate.currentNight(at: now), addingDays: 1), morning = evening.addingTimeInterval(-9*3600)
            let defaults = isolatedDefaults("going-\(id)"), store = GoingNights(defaults: isolatedDefaults("nights-\(id)")), center = StubNotifications()
            defaults.set(true, forKey: "notificationsEnabled")
            let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults("model-\(id)"))
            // Overcast since it was chosen at 90.
            model.forecasts[id] = Forecast(updated: morning, times: clear.times, clouds: clear.times.map { _ in 100 })
            store.go(night(gate, 90), now: now)
            let kept = try #require(store.nights.first)
            store.setDrive(120, for: kept)
            await GoingWatch.check(model, now: morning, center: center, store: store, defaults: defaults)
            let sent = await center.requests
            #expect(sent.filter { $0.id.hasPrefix(GoingWatch.prefix+"leave-") }.count == 1 && sent.filter { $0.id.hasPrefix(GoingWatch.prefix+"fall-") }.count == 1, "\(id): \(sent.map(\.id))")
            #expect(sent.allSatisfy { $0.parkID == id && $0.body.hasPrefix("Park closes at night.") }, "\(sent.map(\.body))")
        }
    }
    /// Two checks asked for at once, each with its own nights and notifications, as this suite's and the host app's are
    /// (it publishes at launch): both are done, neither in place of the other.
    @Test func twoChecksOfDifferentNightsAreBothDone() async throws {
        func sent(_ id: String) async throws -> [String] {
            let gate = try park(id), evening = gate.date(gate.currentNight(at: now), addingDays: 1)
            let defaults = isolatedDefaults("both-\(id)"), store = GoingNights(defaults: isolatedDefaults("both-nights-\(id)")), center = StubNotifications()
            defaults.set(true, forKey: "notificationsEnabled")
            let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults("both-model-\(id)"))
            store.go(night(gate, 90), now: now)
            store.setDrive(120, for: try #require(store.nights.first))
            await GoingWatch.check(model, now: evening.addingTimeInterval(-9*3600), center: center, store: store, defaults: defaults)
            return await center.requests.map(\.parkID)
        }
        async let one = sent("pefo")
        async let two = sent("whsa")
        let both = try await [one, two]
        #expect(both == [["pefo"], ["whsa"]])
    }
    @Test func itNeverRisesInASmartStack() throws {
        for id in Self.ids {
            let gate = try park(id), shut = clearNight(gate), unlocked = clearNight(open(gate))
            let dusk = try #require(NightPlanner.duskWindow(unlocked)).start.addingTimeInterval(600)
            #expect(parts(shut.score) == parts(unlocked.score) && NightPlanner.worthSurfacing(unlocked) && !NightPlanner.worthSurfacing(shut))
            #expect(NightPlanner.duskWindow(shut) == nil && NightPlanner.relevance(at: dusk, nights: [shut]).score == 0 && NightPlanner.relevance(at: dusk, nights: [unlocked]).score > 0)
        }
    }

    // MARK: The best window

    /// A clear forecast night names no best window there, so there is none to write, draw or speak.
    @Test func itNamesNoBestWindow() throws {
        for id in Self.ids {
            let gate = try park(id), shut = clearNight(gate), unlocked = clearNight(open(gate))
            #expect(shut.score.hasForecast && shut.score.value == unlocked.score.value)
            let window = try #require(ClearWindow.find(unlocked, forecast: clear, layers: nil))
            #expect(window.brightest != nil && window.line(park: gate).hasPrefix("Best window: "))
            #expect(ClearWindow.find(shut, forecast: clear, layers: nil) == nil)
        }
    }

    // MARK: Beside the score

    /// One order on every surface: the nightly closing, the closure, the danger alert, closures not
    /// checked. The closing hides none of the others.
    @Test func theLinesStandInOneOrder() throws {
        let whsa = try park("whsa"), jotr = try park("jotr")
        let closure = "Dunes Drive closed", danger = "Extreme heat. Carry water after 10 a.m.", unchecked = "Closures not checked"
        #expect(AccessLine.lines(whsa, closure: closure, danger: danger, unchecked: unchecked) == [.closesAtNight, .closure(closure), .danger(danger)])
        #expect(AccessLine.lines(whsa, closure: closure) == [.closesAtNight, .closure(closure)])
        #expect(AccessLine.lines(whsa, closure: nil, danger: danger) == [.closesAtNight, .danger(danger)])
        #expect(AccessLine.lines(whsa, closure: nil, unchecked: unchecked) == [.closesAtNight, .unchecked(unchecked)])
        #expect(AccessLine.lines(jotr, closure: closure) == [.closure(closure)] && AccessLine.lines(jotr, closure: " ", danger: "", unchecked: nil).isEmpty)
        #expect(AccessLine.closesAtNight.text == "Park closes at night" && AccessLine.closesAtNight.spoken == "Park closes at night.")
        #expect(AccessLine.closure(closure).spoken == Sentences.end(ClosureLine.spoken(closure)) && AccessLine.danger(danger).text == DangerLine.shown(danger))
        #expect(AccessLine.unchecked(unchecked).spoken == "Closures not checked." && AccessLine.unchecked(unchecked).symbol == FaceNote.unchecked.symbol)
        for line in AccessLine.lines(whsa, closure: closure, danger: danger)+[.unchecked(unchecked)] { #expect(UIImage(systemName: line.symbol) != nil, "\(line.symbol)") }
        // Its own mark, so a usual pattern is never taken for an alert.
        #expect(Set([NightGate.symbol, ClosureLine.symbol, DangerLine.symbol, FaceNote.unchecked.symbol]).count == 4)
    }
    /// The sentence Siri, the Live Activity, a message and a widget say: the closing and the alert, both.
    @Test func everySpokenAnswerSaysTheClosingAndTheAlert() throws {
        let whsa = try park("whsa"), tonight = clearNight(whsa), said = "Park closes at night."
        for (closure, danger, alert) in [("Dunes Drive closed", nil, "Closure alert: Dunes Drive closed."), (nil, "Extreme heat", "Safety alert: Extreme heat."), (nil, nil, "")] as [(String?, String?, String)] {
            let lead = Sentences.join([said, alert])
            #expect(ClosureLine.sentence(for: whsa, closure: closure, danger: danger) == lead)
            for voiceOnly in [false, true] {
                #expect(TonightAnswer(night: tonight, closure: closure, danger: danger).dialog(voiceOnly: voiceOnly).hasPrefix(lead))
                #expect(DarkWindowAnswer.dialog(park: whsa, sky: tonight.sky, closure: closure, danger: danger, voiceOnly: voiceOnly).hasPrefix(lead))
            }
            #expect(tonight.widgetSummary(closure: closure, danger: danger).contains(lead))
            #expect(TellSomeone.message(night: tonight, spot: nil, closure: closure, danger: danger).contains("\n\(lead)\n"))
            let attributes = FieldActivityAttributes(night: FieldNight(park: whsa, sky: tonight.sky), score: 84, band: "Excellent", closure: closure, danger: danger)
            let heading = FieldActivityAttributes.ContentState(next: nil, nightVision: false, heading: true)
            #expect(attributes.spokenScore(heading, heading: true) == Sentences.join([lead, "Darkness score 84, Excellent."]))
            #expect(attributes.spokenScore(heading, heading: false) == "Darkness score 84, Excellent.")
        }
        // With both alerts the closure stands for both, as everywhere; an open park says what it always did.
        #expect(ClosureLine.sentence(for: whsa, closure: "Dunes Drive closed", danger: "Extreme heat") == "Park closes at night. Closure alert: Dunes Drive closed.")
        #expect(ClosureLine.sentence(for: open(whsa), closure: "Dunes Drive closed", danger: nil) == ClosureLine.sentence(closure: "Dunes Drive closed", danger: nil))
        #expect(ClosureLine.sentence(for: open(whsa), closure: nil, danger: nil) == nil)
        #expect(tonight.spokenRow(closure: "Dunes Drive closed").hasSuffix("\(said) Closure alert: Dunes Drive closed"))
        #expect(BestNightsInReach.spoken(tonight, closure: nil).hasSuffix(said))
        // A Live Activity started by an earlier build carries no such fact and still decodes.
        let attributes = FieldActivityAttributes(night: FieldNight(park: whsa, sky: tonight.sky), score: 84, band: "Excellent")
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(attributes)) as? [String: Any])
        #expect(object["closesAtNight"] as? Bool == true)
        object["closesAtNight"] = nil
        #expect(try JSONDecoder().decode(FieldActivityAttributes.self, from: JSONSerialization.data(withJSONObject: object)).closesAtNight == nil)
    }
    /// Ask Nyx's records say it once, and no answer may call such a park open tonight.
    @Test func askNyxNeverCallsItOpen() throws {
        let whsa = try park("whsa"), tonight = clearNight(whsa)
        func lookup(_ park: Park) -> NightLookup { NightLookup(parks: [park], forecasts: [park.id: clear], now: now) }
        let record = lookup(whsa).describe(tonight)
        #expect(record.components(separatedBy: NightGate.line).count == 2, "\(record)")
        #expect(!lookup(open(whsa)).describe(clearNight(open(whsa))).contains(NightGate.line))
        let shut = OnDeviceGuide.closedNames([record], lookup: lookup(whsa))
        #expect(shut.contains(whsa.shortName) && OnDeviceGuide.closedNames([], lookup: lookup(open(whsa))).isEmpty)
        #expect(OnDeviceGuide.claimsAccess("\(whsa.shortName) is open tonight.", closed: shut, records: [record]))
        #expect(!OnDeviceGuide.claimsAccess("\(whsa.shortName) scores highest, but the park closes at night.", closed: shut, records: [record]))
    }
    /// Under "Park closes at night" nothing says "No closures": only the cue to read the alerts stays. A park with
    /// no alerts at all, and every other park, keep their sentences. Vision Pro's line and Ask Nyx's record follow.
    @Test func itNeverSaysNoClosures() throws {
        let notice = ParkAlert(id: "n1", title: "Shuttle Schedule", description: "", category: "Information")
        let whole = String(localized: "No closures in the last park update. Check all park alerts before you go.")
        for id in Self.ids {
            let shut = try park(id), code = try #require(shut.nps)
            let cue = AlertRanking.summary([notice], park: shut)
            #expect(cue == String(localized: "Check all park alerts before you go.") && !cue.contains("closure"))
            #expect(AlertRanking.summary([notice], park: open(shut)) == whole)
            #expect(AlertRanking.summary([], park: shut) == AlertRanking.summary([], park: open(shut)))
            #expect(ScoreInputs(alerts: ParkAlertsCache(updated: now, alerts: [code: [notice]])).accessNote(shut) == cue)
            // Ask Nyx: the record quoted back passes; "no closures" of such a park does not.
            let lookup = NightLookup(parks: [shut], forecasts: [shut.id: clear], now: now)
            let record = Phrase.sentences([lookup.describe(clearNight(shut)), AlertRanking.nothingListed([notice], park: shut)])
            let closed = OnDeviceGuide.closedNames([record], lookup: lookup)
            #expect(!record.contains("No closures") && !OnDeviceGuide.claimsAccess("\(shut.shortName): the park closes at night. \(cue)", closed: closed, records: [record]))
            #expect(OnDeviceGuide.claimsAccess("\(shut.shortName) has no closures.", closed: closed, records: [record]))
        }
        #expect(AlertRanking.summary([notice], park: try park("jotr")) == whole)
    }
    /// The heading over these parks ("Listed last") stands only where it is true: after every open place in a
    /// ranked list, never in a list in another order, nor over a list of nothing else.
    @Test func aRankedListPartsWhereTheseParksBegin() throws {
        let nights = [night(try park("whsa"), 95), night(try park("jotr"), 10), night(try park("pefo"), 97), night(try park("zion"), 60)]
        func ids(_ parts: (open: [Night], last: [Night])) -> [[String]] { [parts.open.map(\.park.id), parts.last.map(\.park.id)] }
        let ranked = nights.sorted(by: NightPlanner.better)
        #expect(ids(NightPlanner.partedAtNight(ranked) { $0.park }) == [["zion", "jotr"], ["pefo", "whsa"]])
        #expect(ids(NightPlanner.partedAtNight(nights) { $0.park }) == [["whsa", "jotr", "pefo", "zion"], []])
        #expect(ids(NightPlanner.partedAtNight(Array(ranked.suffix(2))) { $0.park }) == [["pefo", "whsa"], []])
        #expect(ids(NightPlanner.partedAtNight(Array(ranked.prefix(2))) { $0.park }) == [["zion", "jotr"], []])
        #expect(ids(NightPlanner.partedAtNight([Night]()) { $0.park }) == [[], []])
    }
    /// A saved event says the closing in its own words, never as news from the last park update.
    @Test func aCalendarEventSaysTheClosingAsItIs() throws {
        let whsa = try park("whsa")
        let notes = CalendarDraft(night: clearNight(whsa), closure: "Dunes Drive closed").notes
        #expect(notes.contains("\nPark closes at night.\nThe last park update listed a closure: Dunes Drive closed\n"), "\(notes)")
        #expect(CalendarDraft(night: clearNight(whsa), closure: nil).notes.contains("\nPark closes at night.\n"))
        #expect(!CalendarDraft(night: clearNight(open(whsa)), closure: nil).notes.contains("closes at night"))
    }
    /// The line reads in every language Nyx ships in.
    @Test func theLineIsInEveryLanguage() throws {
        var said: Set<String> = []
        for language in ["en", "es", "de", "fr", "ja"] {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj")), bundle = try #require(Bundle(path: path))
            let text = bundle.localizedString(forKey: "night.Park closes at night", value: "missing", table: nil)
            #expect(text != "missing" && !text.isEmpty)
            said.insert(text)
        }
        #expect(said.count == 5)
    }
}
