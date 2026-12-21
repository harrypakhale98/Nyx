import AppIntents
import Foundation
import WidgetKit

/// "Start field mode at Joshua Tree" from Siri, Shortcuts or Spotlight. Opens the app on the field
/// screen for tonight at that park. Without a park ("I'm stargazing"), the last park used in the
/// field, else the starting park: the app's root view decides, as for the Control Center button.
struct StartFieldModeIntent: AppIntent {
    static let title: LocalizedStringResource="Start field mode"
    static let description=IntentDescription("Opens a dark, red field screen for tonight at a park or dark-sky place: when true darkness begins, the Moon, the Milky Way core and where to look. Without a park, it opens at the park you last used in the field, or your starting park.")
    static let supportedModes: IntentModes = .foreground
    @Parameter(title:"Park",description:"Leave empty for the park you last used in the field, or your starting park.") var park: ParkEntity?
    static var parameterSummary: some ParameterSummary { Summary("Start field mode at \(\.$park)") }
    init() {}
    init(park: ParkEntity?) { self.park=park }
    func perform() async throws -> some IntentResult {
        FieldModeRequest.post(parkID:park?.id)
        return .result()
    }
}

/// The "Open sky" button on a "core is up" alarm: night vision on, then field mode for that park,
/// so the eyes go from the dark room to a red screen and never to a bright Lock Screen.
struct OpenSkyIntent: LiveActivityIntent {
    static let title: LocalizedStringResource="Open the sky"
    static let description=IntentDescription("Opens Nyx's red field screen for tonight, with night vision on.")
    static let isDiscoverable=false
    static let supportedModes: IntentModes = .foreground
    @Parameter(title:"Park") var parkID: String
    init() {}
    init(parkID: String) { self.parkID=parkID }
    func perform() async throws -> some IntentResult {
        // What night vision was before this tap, so leaving field mode puts it back (`FieldSession`).
        // Field mode already open set it itself, and keeps what it was before.
        if await MainActor.run(body:{ !FieldPresenter.isOpen(in:nil) }) { FieldPrior.tapped() }
        // As the Control Center switch turns it (widgets, controls, the watch), but no turn by hand:
        // field mode puts back what was kept, and At dusk resumes from there.
        await NightVisionFollowers.set(true,byHand:false)
        FieldModeRequest.post(parkID:parkID)
        return .result()
    }
}
/// What field mode and "Open sky" write down before they turn night vision on. What is already kept stays
/// (a second tap, or a second session the same night after Nyx was closed): by then the red is field mode's
/// own, not the person's.
nonisolated extension FieldPrior {
    /// "Open sky" was tapped: field mode records what it changed on entry, and by then night vision is on.
    static func tapped(now: Date = .now, defaults: UserDefaults = SharedSettings.defaults) {
        guard standing(now:now,defaults) == nil else { return }
        keep(Kept(on:own(defaults),at:now,until:nil),defaults)
    }
    /// Field mode begins, for a night from `sunset` (nil: the Sun has been down all day) that is over at `end`.
    static func begin(from sunset: Date? = nil, until end: Date, now: Date = .now, defaults: UserDefaults = SharedSettings.defaults) {
        keep(Kept(on:standing(now:now,defaults)?.on ?? own(defaults),at:now,from:sunset,until:end),defaults)
    }
    /// Field mode closed before it began: a tap's value belongs to the session that tap opened, never to a later one.
    static func dropTap(_ defaults: UserDefaults = SharedSettings.defaults) {
        if let kept=kept(defaults), kept.until == nil { drop(defaults) }
    }
    /// The person's own setting: under a Stargazing Focus, what it was before the Focus turned it on.
    private static func own(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey:StargazingFocus.holdsNightVision(defaults) ? StargazingFocus.priorKey : NightLook.nightVisionKey)
    }
}

/// A "Stargazing" Focus: while it is on, Nyx turns night vision on and offers field mode on
/// Tonight. When the Focus ends, night vision returns to what it was, unless the person changed
/// it in the meantime.
///
/// The system calls `perform()` when the Focus starts, changes and ends, and also when Nyx
/// launches. With no Focus on, it passes the parameters' defaults (`current` does not throw: it
/// hands back a default instance, seen on the iOS 27 simulator). So the defaults are "off", and
/// "off" means "no Stargazing Focus": the person switches on what the Focus should do.
struct StargazingFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource="Stargazing"
    static let description=IntentDescription("Turns on Nyx's red night-vision palette and offers field mode while this Focus is on.")
    @Parameter(title:"Night vision",default:false) var nightVision: Bool
    @Parameter(title:"Offer field mode",default:false) var offerField: Bool
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title:"Stargazing",subtitle:Self.subtitle(nightVision:nightVision,offerField:offerField))
    }
    /// One whole resource per state, so each is in the catalog (a nested choice of literals is not).
    static func subtitle(nightVision:Bool,offerField:Bool)->LocalizedStringResource {
        if nightVision { return LocalizedStringResource("Night vision on") }
        if offerField { return LocalizedStringResource("Field mode offered") }
        return LocalizedStringResource("Nothing changes yet")
    }
    // The app's hook for the watch is read on the main actor, as for the Siri switch.
    @MainActor func perform() async throws -> some IntentResult {
        StargazingFocus.apply(nightVision:nightVision,offerField:offerField)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        // A followed night's Live Activity and a watch on Match iPhone take the new colours too, even
        // with Nyx in the background (the app's hook when it is running, as for the control).
        let on=SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey)
        if let changed=NightVisionFollowers.changed { await changed(on) } else { await FieldActivities.refresh(nightVision:on) }
        return .result()
    }
}
