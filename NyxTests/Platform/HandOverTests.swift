import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import Nyx

/// What one part of Nyx hands another without being asked: the kept aurora forecast to the model at launch,
/// the starting point to Apple Watch, and tonight's answer from Assistive Access to the widgets and the watch.
@MainActor struct HandOverTests {
    private func model(_ defaults: UserDefaults) -> PlanModel {
        PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: defaults)
    }
    /// Polls until `condition` holds, at most five seconds. Returns whether it did.
    private func held(_ condition: () -> Bool) async -> Bool {
        let clock=ContinuousClock(), end=clock.now.advanced(by: .seconds(5))
        while !condition(), clock.now<end { try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }
    private final class Seen { var appeared=false }
    /// Shows `view` in a window of its own, so its `onChange` and tasks run as they do in the app, until `body` returns.
    private func showing(_ view: some View, _ body: () async throws -> Void) async throws {
        let scene=try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first, "the test host has no window scene")
        let seen=Seen(), window=UIWindow(windowScene: scene)
        window.rootViewController=UIHostingController(rootView: view.onAppear { seen.appeared=true })
        window.isHidden=false
        window.layoutIfNeeded()
        defer { window.isHidden=true; window.rootViewController=nil }
        let appeared=await held { seen.appeared }
        try #require(appeared, "the view never appeared")
        try await body()
    }

    // MARK: Launch

    /// The aurora forecast kept on disk is in the model from launch, with nothing asked of NOAA: offline, What's up
    /// and the watch once had none until a refresh. Switched off, it stays out.
    @Test func theKeptAuroraForecastIsThereAtLaunch() async throws {
        // The launch reads go by the app's own switch, in its own defaults and folder: what the folder had is put back.
        try #require(NetworkService.aurora.isOn(), "Aurora forecast is off in the test host")
        let file=CacheDirectory.url.appendingPathComponent("nyx-aurora.json"), before=try? Data(contentsOf: file)
        defer { if let before { try? before.write(to: file, options: .atomic) } else { try? FileManager.default.removeItem(at: file) } }
        let now=Date.now, start=Date(timeIntervalSince1970: (now.timeIntervalSince1970/10_800).rounded(.down)*10_800)
        let written=AuroraOutlook(updated: Date(timeIntervalSince1970: (now.timeIntervalSince1970-600).rounded()),
                                  periods: (0..<8).map { .init(start: start.addingTimeInterval(Double($0)*10_800), kp: 6.33, predicted: true) })
        CacheDirectory.write(written, name: "aurora")
        let preload=CachePreload.start()
        _=await preload.contents()
        // `written`, unless the host app's own refresh replaced it in between: then what it wrote.
        let kept=[written, CacheDirectory.read(AuroraOutlook.self, name: "aurora") ?? written]

        let noaa=StubHTTP([:]), service=AuroraService(transport: noaa, persist: false)
        let launched=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: service, preload: preload, defaults: isolatedDefaults())
        await launched.cachesReady()
        let shown=try #require(launched.aurora, "no aurora forecast after launch")
        #expect(kept.contains(shown))
        #expect(await service.cached() == shown)

        let defaults=isolatedDefaults()
        defaults.set(false, forKey: NetworkService.aurora.key)
        let off=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: AuroraService(transport: noaa, persist: false),
                          preload: preload, defaults: defaults)
        await off.cachesReady()
        #expect(off.aurora == nil)
        #expect(await noaa.urls.isEmpty)
    }

    // MARK: Apple Watch

    /// Another starting town with the same nearest park is handed to the watch, whose At dusk turns by the town: from
    /// Palm Springs to Indio the home park stays Joshua Tree and nothing followed changes, so the watch once kept the old town.
    /// A test has no paired watch: that the push ran is read from what it does first, reading the saved spots a model without
    /// any does not have yet (`SavedSkySync.pushWatch`).
    @Test func anotherTownNearTheSameParkIsHandedToTheWatch() async throws {
        let palm=try #require(StartingPlaces.all.first { $0.id == "Palm Springs, CA" }), indio=try #require(StartingPlaces.all.first { $0.id == "Indio, CA" })
        let model=model(isolatedDefaults())
        model.choose(palm)
        let from=try #require(NightVisionDusk.startingPoint(model))
        try await JournalAccessTurn.run {
            let store=try #require(JournalStore.open(inMemory: true).container)
            store.mainContext.insert(SavedSpot(name: "Pullout", latitude: 34, longitude: -116, timeZoneID: "America/Los_Angeles", countryCode: "US", region: "CA"))
            try store.mainContext.save()
            JournalAccess.configure(container: store, unavailable: false)
            try await showing(Color.clear.savedUpkeep(saved: [], spots: []).environment(model)) {
                try #require(model.spots.isEmpty && model.homeID == "jotr")
                model.choose(indio)
                #expect(model.homeID == "jotr" && NightVisionDusk.startingPoint(model) != from)
                let handedOver=await held { !model.spots.isEmpty }
                #expect(handedOver, "the new town was not handed over")
            }
        }
    }
    /// A new answer for tonight at a place already followed is something new to hand over, for its own night.
    @Test func aNewAnswerForTonightIsHandedOver() throws {
        let model=model(isolatedDefaults())
        model.choose(parkID: "jotr")
        let before=model.savedSync.followedData(model)
        model.tonightPickID="jotr"
        let after=model.savedSync.followedData(model)
        #expect(after.ids == before.ids && after != before)
        #expect(model.savedSync.followedData(model) == after)
    }

    // MARK: Assistive Access

    /// Assistive Access's Tonight records the place it names, as Tonight does, so the widgets and the watch follow it.
    /// Before a starting point is chosen its answer is only an example: none is recorded, and an old one is let go.
    @Test func assistiveAccessRecordsTonightsPick() async throws {
        let store=try #require(JournalStore.open(inMemory: true).container)
        func screen(_ model: PlanModel) -> some View { NavigationStack { AssistiveTonight() }.environment(model).modelContainer(store) }
        let chosen=model(isolatedDefaults())
        chosen.choose(parkID: "jotr")
        await chosen.cachesReady()
        await chosen.catalogReady()
        await chosen.prepareReach(chosen.placesInReach().places)
        let best=try #require(AssistiveTonight.best(chosen))
        try #require(chosen.tonightPickID == nil)
        try await showing(screen(chosen)) {
            let recorded=await held { chosen.tonightPickID == best.id }
            #expect(recorded, "recorded \(chosen.tonightPickID ?? "nothing"), shows \(best.id)")
            #expect(chosen.tonightPick == best.id)
        }

        let example=model(isolatedDefaults())
        try #require(!example.startChosen)
        await example.cachesReady()
        await example.catalogReady()
        await example.prepareReach(example.placesInReach().places)
        try #require(AssistiveTonight.best(example) != nil)
        example.tonightPickID="zion"
        try await showing(screen(example)) {
            let letGo=await held { example.tonightPickID == nil }
            #expect(letGo, "an example was left recorded")
        }
    }
}
