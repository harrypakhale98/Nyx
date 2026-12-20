import Foundation
import Testing
@testable import Nyx

/// Vision Pro's "Tonight's darkness score" with Park alerts switched off (round 1, S2): the park
/// update counts as checked only while the switch is on, as iPhone Siri reads it (`IntentSky`), so
/// a park with no known closure hears that alerts are off; a closure already on the headset is
/// still said. The intent lives in the visionOS target, which has no test target of its own, so its
/// call is read from source and the words it feeds are checked here.
struct VisionSiriAlertsTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let closure = ParkAlert(id: "a1", title: "Keys View Road Closed", description: "", category: "Park Closure")

    /// The darkness intent hands `ScoreInputs` the stored update only while the switch is on.
    @Test func darknessIntentPassesAlertsOnlyWhileTheSwitchIsOn() throws {
        let source = try String(contentsOf: Self.root.appending(path: "NyxVision/Intents/VisionIntents.swift"), encoding: .utf8)
        let intent = try #require(source.firstRange(of: "struct DarknessIntent").map { String(source[$0.lowerBound...]) }?.components(separatedBy: "\n}\n").first)
        let inputs = try #require(intent.split(separator: "\n").first { $0.contains("ScoreInputs(") })
        #expect(inputs.contains("alerts: alertsOn ?"), "With Park alerts off, Siri must not count the stored update as checked: \(inputs)")
    }

    /// What those inputs say: off with no closure, that alerts are off; off with a known closure, the closure.
    @Test func switchedOffSaysSoAndKeepsAKnownClosure() throws {
        let jotr = try park("jotr")
        let night = NightPlanner.night(park: jotr, sky: AstronomyEngine().conditions(for: jotr, on: jotr.currentNight(at: .now)),
                                       forecast: nil, detail: nil, now: .now)
        let alertsOff = String(localized: "Park alerts are off in Your privacy, so closures are not checked.")
        let off = ScoreInputs(smokeKnown: [jotr.id], alertsOn: false, alerts: nil)
        #expect(off.answer(night, closure: nil).dialog().contains(alertsOff))
        let title = Self.closure.displayTitle(park: jotr)
        let kept = off.answer(night, closure: title).dialog()
        #expect(kept.contains(title) && !kept.contains(alertsOff))
    }
}
