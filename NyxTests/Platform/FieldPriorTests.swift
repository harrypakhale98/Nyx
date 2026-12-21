import Foundation
import Testing
@testable import Nyx

/// iOS may close Nyx in a pocket with field mode open. Night vision stays red while that night runs and is as the
/// person had it the next day (`FieldPrior`, `NightVisionDusk.settle`).
@MainActor struct FieldPriorTests {
    private let opened=Date(timeIntervalSince1970: 1_800_000_000)
    private var sunrise: Date { opened.addingTimeInterval(8*3600) }
    private var sunset: Date { opened.addingTimeInterval(-2*3600) }
    private var sameNight: Date { opened.addingTimeInterval(3*3600) }
    private var nextDay: Date { opened.addingTimeInterval(14*3600) }
    private func suite(on: Bool) throws -> UserDefaults {
        let name="FieldPriorTests-\(UUID().uuidString)"
        let defaults=try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(on, forKey: NightLook.nightVisionKey)
        return defaults
    }
    private func model() -> PlanModel {
        PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora,
                  defaults: UserDefaults(suiteName: "FieldPriorTests-model-\(UUID().uuidString)") ?? .standard)
    }
    /// Field mode as `FieldSession.begin` turns it on.
    private func field(_ defaults: UserDefaults, at now: Date) {
        FieldPrior.begin(from: sunset, until: sunrise, now: now, defaults: defaults)
        defaults.set(true, forKey: NightLook.nightVisionKey)
    }
    private func red(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: NightLook.nightVisionKey) }

    @Test func reopenedTheSameNightStaysRed() throws {
        let defaults=try suite(on: false)
        field(defaults, at: opened)
        NightVisionDusk.settle(model(), defaults: defaults, now: sameNight)
        #expect(red(defaults) && FieldPrior.holds(now: sameNight, defaults))
    }
    @Test func reopenedTheNextDayIsAsItWas() throws {
        let defaults=try suite(on: false)
        field(defaults, at: opened)
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(!red(defaults) && FieldPrior.kept(defaults) == nil)
    }
    @Test func nightVisionOnBeforeFieldModeStaysOn() throws {
        let defaults=try suite(on: true)
        field(defaults, at: opened)
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(red(defaults) && FieldPrior.kept(defaults) == nil)
    }
    /// Turned off and on again by hand that night: the person's red, so it stays the next day. And off stays off.
    @Test(arguments: [true, false]) func aTurnByHandSinceWins(_ chosen: Bool) throws {
        let defaults=try suite(on: !chosen)
        field(defaults, at: opened)
        NightVisionMode.turnedByHand(chosen, defaults, now: sameNight)
        defaults.set(chosen, forKey: NightLook.nightVisionKey)
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(red(defaults) == chosen)
    }
    /// The same for the choice in Settings.
    @Test func aChoiceInSettingsSinceWins() throws {
        let defaults=try suite(on: false), model=model()
        field(defaults, at: opened)
        NightVisionDusk.choose(.on, model: model, defaults: defaults)
        NightVisionDusk.settle(model, defaults: defaults, now: nextDay)
        #expect(red(defaults))
    }
    /// A second session the same night keeps the first one's value, never the red field mode itself turned on.
    @Test func aSecondSessionTheSameNightKeepsTheFirstValue() throws {
        let defaults=try suite(on: false)
        field(defaults, at: opened)
        field(defaults, at: sameNight)
        #expect(FieldPrior.take(defaults) == false)
        field(defaults, at: opened)
        field(defaults, at: sameNight)
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(FieldPrior.kept(defaults) == nil)
    }
    /// A Stargazing Focus still on the next day keeps its red; once it ends, the person's own setting is back.
    /// Whichever came first, the Focus or field mode.
    @Test(arguments: [true, false]) func aFocusKeepsItsRedAndThenGivesBack(_ focusFirst: Bool) throws {
        let defaults=try suite(on: false)
        if focusFirst { StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: opened) }
        field(defaults, at: opened)
        if !focusFirst { StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: opened) }
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(red(defaults) && FieldPrior.kept(defaults) == nil)
        StargazingFocus.apply(nightVision: false, offerField: false, defaults: defaults, now: nextDay)
        #expect(!red(defaults))
    }
    /// A Focus that ends during field mode leaves the red to it, then the next day gives back.
    @Test func aFocusEndingInTheFieldLeavesTheRed() throws {
        let defaults=try suite(on: false)
        StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: opened)
        field(defaults, at: opened)
        StargazingFocus.apply(nightVision: false, offerField: false, defaults: defaults, now: sameNight)
        #expect(red(defaults))
        NightVisionDusk.settle(model(), defaults: defaults, now: nextDay)
        #expect(!red(defaults))
    }
    /// Opened in the afternoon to try it, then closed by iOS: nothing is held before sunset, with At dusk or
    /// without, and from sunset on that night's red stands as any other's.
    @Test(arguments: [true, false]) func beforeSunsetNothingIsHeld(_ atDusk: Bool) throws {
        let defaults=try suite(on: false), model=model(), jotr=try park("jotr")
        model.choose(parkID: "jotr")
        defaults.set(atDusk, forKey: NightVisionMode.atDuskKey)
        let afternoon=try #require(jotr.calendar.date(from: DateComponents(year: 2026, month: 10, day: 7, hour: 15)))
        let sky=NightPlanner(forecasts: [:]).night(jotr, on: jotr.currentNight(at: afternoon), now: afternoon).sky, dusk=try #require(FieldNight.begins(sky))
        try #require(dusk>afternoon && dusk == sky.sunset)
        FieldPrior.begin(from: dusk, until: FieldNight.ends(sky), now: afternoon, defaults: defaults)
        defaults.set(true, forKey: NightLook.nightVisionKey)
        #expect(!FieldPrior.holds(now: dusk.addingTimeInterval(-60), defaults) && FieldPrior.holds(now: dusk, defaults))
        NightVisionDusk.settle(model, defaults: defaults, now: dusk.addingTimeInterval(2*3600))
        #expect(red(defaults) && FieldPrior.kept(defaults) != nil)
        NightVisionDusk.settle(model, defaults: defaults, now: afternoon.addingTimeInterval(3600))
        #expect(!red(defaults) && FieldPrior.kept(defaults) == nil)
    }
    /// A window let go behind other apps is as Nyx closed: the night's red stays. One closed in front gives back at once.
    @Test func aWindowLetGoInTheBackgroundKeepsTheNight() throws {
        let defaults=try suite(on: false)
        field(defaults, at: opened)
        #expect(FieldPrior.leave(away: true, now: sameNight, defaults) == nil && FieldPrior.holds(now: sameNight, defaults))
        #expect(FieldPrior.leave(away: false, now: sameNight, defaults) == false && FieldPrior.kept(defaults) == nil)
        field(defaults, at: opened)
        #expect(FieldPrior.leave(away: true, now: nextDay, defaults) == true)
    }
    /// On, then a Focus, then off by hand: off through field mode and after the Focus.
    @Test func offByHandDuringAFocusStaysOff() throws {
        let defaults=try suite(on: true)
        StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: opened)
        NightVisionMode.turnedByHand(false, defaults, now: opened)
        defaults.set(false, forKey: NightLook.nightVisionKey)
        #expect(!StargazingFocus.holdsNightVision(defaults))
        field(defaults, at: opened)
        // As `FieldSession.end` puts it back.
        let earlier=FieldPrior.take(defaults)
        #expect(earlier == false)
        if let earlier, !StargazingFocus.holdsNightVision(defaults) { defaults.set(earlier, forKey: NightLook.nightVisionKey) }
        #expect(!red(defaults))
        // Asked again by the same Focus, it does not take the red back.
        StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: sameNight)
        #expect(!red(defaults))
        StargazingFocus.apply(nightVision: false, offerField: false, defaults: defaults, now: sameNight)
        #expect(!red(defaults) && !StargazingFocus.holdsNightVision(defaults))
    }
    /// And on by hand during a Focus stays on after it, from the toolbar or from Settings.
    @Test(arguments: [true, false]) func onByHandDuringAFocusStaysOn(_ settings: Bool) throws {
        let defaults=try suite(on: false)
        StargazingFocus.apply(nightVision: true, offerField: true, defaults: defaults, now: opened)
        if settings { NightVisionDusk.choose(.on, model: model(), defaults: defaults) } else { NightVisionMode.turnedByHand(true, defaults, now: opened) }
        StargazingFocus.apply(nightVision: false, offerField: false, defaults: defaults, now: sameNight)
        #expect(red(defaults))
    }
    /// Two iPad windows in field mode, the second finding the screen as the first dimmed it: the last to close
    /// puts back what the first one found, whichever that is.
    @Test func theLastWindowGivesTheScreenBack() {
        var screen=FieldScreen()
        #expect(screen.opened((0.8, false)).brightness == 0.8)
        #expect(screen.opened((0.12, true)).brightness == 0.8)
        #expect(screen.closed() == nil)
        let back=screen.closed()
        #expect(back?.brightness == 0.8 && back?.idle == false)
        // The next night starts afresh.
        #expect(screen.opened((0.5, true)).brightness == 0.5)
        let next=screen.closed()
        #expect(next?.brightness == 0.5 && next?.idle == true)
    }
    /// At dusk never turns the red off while that night runs, though dawn came earlier where the person plans from.
    /// The next day the Sun decides.
    @Test func atDuskWaitsForTheNightToEnd() throws {
        let defaults=try suite(on: false), model=model(), jotr=try park("jotr")
        model.choose(parkID: "jotr")
        func local(_ day: Int, _ hour: Int) throws -> Date { try #require(jotr.calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))) }
        defaults.set(true, forKey: NightVisionMode.atDuskKey)
        FieldPrior.begin(until: try local(8, 11), now: try local(7, 22), defaults: defaults)
        defaults.set(true, forKey: NightLook.nightVisionKey)
        let morning=try local(8, 9)
        #expect(NightVisionDusk.plan(model, defaults: defaults, now: morning)?.on == false)
        NightVisionDusk.settle(model, defaults: defaults, now: morning)
        NightVisionDusk.apply(model, defaults: defaults, now: morning)
        #expect(red(defaults))
        NightVisionDusk.settle(model, defaults: defaults, now: try local(8, 12))
        #expect(!red(defaults))
    }
}
