import AppIntents
import SwiftUI
import WidgetKit

/// Siri and Shortcuts on the wrist: tonight's score where Tonight shows it, when it is dark and
/// what's up there, the dark-adaptation clock, and night vision. Each answers from what is already
/// on the watch; none touches the network.
struct NyxWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WristTonightIntent(), phrases: ["How dark is it tonight in \(.applicationName)", "What's tonight's darkness score in \(.applicationName)"],
                    shortTitle: "Tonight's sky", systemImageName: "moon.stars")
        // The iPhone's phrases, names and symbols for the park Tonight shows; the wrist has no park to name.
        AppShortcut(intent: WristDarkTonightIntent(), phrases: ["When is it dark tonight in \(.applicationName)"], shortTitle: "True darkness", systemImageName: "moon.haze")
        AppShortcut(intent: WristWhatsUpIntent(), phrases: ["What's up tonight in \(.applicationName)"], shortTitle: "What's up", systemImageName: "sparkles")
        AppShortcut(intent: WristNextShowerIntent(), phrases: ["Where should I watch the next meteor shower in \(.applicationName)", "When is the next meteor shower in \(.applicationName)", "Where should I watch the \(\.$shower) in \(.applicationName)"],
                    shortTitle: "Next meteor shower", systemImageName: "sparkle")
        AppShortcut(intent: StartAdaptationIntent(), phrases: ["Start dark adaptation in \(.applicationName)", "Adapt my eyes to the dark with \(.applicationName)"],
                    shortTitle: "Dark adaptation", systemImageName: "eye")
        // The iPhone's phrases and name: "night vision" is the feature's only name, spoken too.
        AppShortcut(intent: RedLightOnIntent(), phrases: ["Turn on night vision in \(.applicationName)", "Turn on \(.applicationName) night vision"],
                    shortTitle: "Night vision", systemImageName: "flashlight.on.circle.fill")
    }
}

/// "How dark is it tonight in Nyx?" on the wrist: the park Tonight shows (kept on the watch, else
/// the darkest saved park, else the iPhone's starting park), scored on the watch from the context the
/// iPhone last sent. Read only; a closure comes first.
struct WristTonightIntent: AppIntent {
    static let title: LocalizedStringResource = "Tonight's darkness score"
    static let description = IntentDescription("The darkness score tonight at the place Nyx follows on the wrist, from the last forecast your phone sent.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: WristTonightAnswer.dialog(now: .now, voiceOnly: voiceOnly)))
    }
}

/// "When is it dark tonight in Nyx?" on the wrist: true darkness, start to end, at the park Tonight
/// shows, in the park's own time, or plainly that there is none at this latitude, in the iPhone's
/// words (`DarkWindowAnswer`). A closure is said first.
struct WristDarkTonightIntent: AppIntent {
    static let title: LocalizedStringResource = "When true darkness falls tonight"
    static let description = IntentDescription("Says when true darkness begins and ends tonight at the place Nyx follows on the wrist, in the place's own time, worked out on this watch.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date.now
        guard let featured = WristTonightAnswer.featured(now: now) else { return .result(dialog: IntentDialog(stringLiteral: WristTonightAnswer.noPlace)) }
        let park = featured.night.park
        let dialog = DarkWindowAnswer.dialog(park: park, sky: featured.night.sky, closure: featured.context?.closures[park.id], danger: featured.context?.danger(park), voiceOnly: voiceOnly)
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

/// "What's up tonight in Nyx?" on the wrist: the first three things in What's up at the park Tonight
/// shows, in the iPhone's words (`WhatsUpAnswer`), with aurora from the Kp forecast the iPhone last sent.
struct WristWhatsUpIntent: AppIntent {
    static let title: LocalizedStringResource = "What's up tonight"
    static let description = IntentDescription("Names what is worth seeing tonight at the place Nyx follows on the wrist: the Milky Way core, bright planets, a meteor shower or an eclipse, with times in the place's own time.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date.now
        guard let featured = WristTonightAnswer.featured(now: now) else { return .result(dialog: IntentDialog(stringLiteral: WristTonightAnswer.noPlace)) }
        let park = featured.night.park, sky = featured.night.sky, context = featured.context
        let whatsUp = WhatsUp(park: park, sky: sky, isTonight: true, aurora: AuroraForecast.item(context?.aurora, park: park, sky: sky, now: now))
        let dialog = WhatsUpAnswer.dialog(whatsUp, park: park, closure: context?.closures[park.id], danger: context?.danger(park), voiceOnly: voiceOnly)
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

extension AppIntent {
    /// watchOS 27: Siri answers with no screen in view, so the answer keeps only what matters.
    nonisolated var voiceOnly: Bool {
        if #available(watchOS 27.0, *) { return systemContext.isVoiceOnly }
        return false
    }
}

/// The spoken answer apart from the intent: the same park and night as Tonight (`WatchStore.featured`).
nonisolated enum WristTonightAnswer {
    static func dialog(now: Date, voiceOnly: Bool = false) -> String {
        guard let featured = featured(now: now) else { return noPlace }
        return dialog(featured.night, context: featured.context, now: now, voiceOnly: voiceOnly)
    }
    /// Tonight's night at the park Tonight shows (kept on the watch, else the darkest saved park, else
    /// the iPhone's starting park), with the context the iPhone last sent; nil before any place is chosen.
    static func featured(now: Date) -> (night: Night, context: WatchContext?)? {
        let context = WatchSky.readContext()
        let parks = (try? ParkData.load()) ?? []
        let nights = WatchSky.candidates(in: parks, context: context, pinned: WatchSky.pinnedPark, now: now).map { park in
            WatchSky.night(park, evening: park.currentNight(at: now), forecast: context?.cloudForecasts[park.id], detail: context?.forecastDetails[park.id], now: now,
                           climate: context?.climate ?? .shared)
        }
        return NightPlanner.best(nights).map { ($0, context) }
    }
    static var noPlace: String { String(localized: "No place chosen yet. Save one in Nyx on iPhone, or choose one in Nyx on this watch.") }
    /// The iPhone's answer (`TonightAnswer`): a closure first, else a danger alert, smoke that holds the
    /// score down, and where Nyx cannot know the closures, or the iPhone's switches leave closures or smoke
    /// out. Only the clouds are the wrist's own: when the iPhone sent them.
    static func dialog(_ night: Night, context: WatchContext?, now: Date, voiceOnly: Bool = false) -> String {
        TonightAnswer(night: night, closure: context?.closures[night.park.id], danger: context?.danger(night.park), clouds: clouds(night, context: context, now: now),
                      smokeNote: context?.smokeNote(night.park, night: night), unchecked: WatchContext.alertsNote(night.park, from: context)).dialog(voiceOnly: voiceOnly)
    }
    /// What the clouds rest on, honestly: the forecast and when the iPhone sent it, or why there is none.
    static func clouds(_ night: Night, context: WatchContext?, now: Date) -> String {
        guard let context else { return Sentences.join([night.basisCaption() ?? String(localized: "Includes cloud forecast."), WatchSky.unsyncedNote(night, context: nil) ?? ""]) }
        let source = WatchSky.cloudSource(night.park, context: context, now: now)
        if night.score.hasForecast {
            // The iPhone resends a context unchanged (offline, forecasts off, "Update from iPhone"), so a
            // recent send can carry an old forecast: then the forecast's own age is said too.
            let time = context.sent.formatted(date: .omitted, time: .shortened)
            // Closed once (`Sentences.end`): a shortened time can end in its own full stop ("4:10 p.m.").
            let sent = Sentences.end(Calendar.current.isDate(context.sent, inSameDayAs: now)
                ? String(localized: "From the cloud forecast your iPhone sent at \(time)")
                : String(localized: "From the cloud forecast your iPhone sent on \(context.sent.formatted(.dateTime.weekday(.wide))) at \(time)"))
            return Sentences.join([sent, source.explainsItself ? source.line(for: night.park) : nil].compactMap { $0 })
        }
        return Sentences.join([night.basisCaption(), source.explainsItself ? source.line(for: night.park) : nil].compactMap { $0 })
    }
}

/// "Turn on night vision in Nyx": night vision On, as the Control Center control's On. Its own
/// intent, in the app, because the control's (`RedLightIntent`) lives in the widget extension. The
/// type keeps its name so shortcuts people already built keep working.
struct RedLightOnIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn on night vision"
    static let description = IntentDescription("Keep Nyx red on the wrist, day or night, to protect dark-adapted eyes.")
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        WatchSky.setPalette(.red)
        return .result(dialog: IntentDialog(stringLiteral: String(localized: "Night vision is on. Nyx stays red, day or night, until you change Night vision in Parks.")))
    }
}

/// Takes the requests the dark-adaptation intent leaves (`AdaptationRequest`): starts the app's own
/// clock and the reminders, and opens the red screen for the park on Tonight (with no moments under
/// the clock before any place is chosen). The first time, the
/// reminders wait: the screen opens with Nyx's line about the wrist taps up, and the system asks only
/// after Continue, as the screen's own Start does. The one presenter of the red screen
/// (`WatchStore.adaptationCover`): the eye button opens it here too, so a request that comes while
/// it is up hands its line to the open screen. Also keeps the clock's complication in step when
/// the clock starts or stops.
struct AdaptationRequests: ViewModifier {
    @Environment(WatchStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var debugOpened = false
    #endif
    func body(content: Content) -> some View {
        @Bindable var store = store
        content
            .fullScreenCover(item: $store.adaptationCover) { cover in DarkAdaptationView(park: cover.park).environment(store) }
            // A presentation's scroll indicator follows the view that presents it, not the cover's own
            // setting: a white bar on the red screen otherwise. The root sets it too (its own setting,
            // closer to the cover, wins), so this one is a backstop.
            .scrollIndicators(store.adaptationCover == nil ? .automatic : .never)
            .onAppear { take() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { take() } }
            .onReceive(NotificationCenter.default.publisher(for: AdaptationRequest.notification)) { _ in take() }
            .onChange(of: store.adaptation) { WidgetCenter.shared.reloadTimelines(ofKind: AdaptationRequest.complicationKind) }
    }
    private func take() {
        #if DEBUG
        if debugTake() { return }
        #endif
        guard WatchDebug.screen == nil, let start = AdaptationRequest.take() else { return }
        // The same start the intent stored, so a clock already running keeps its minutes.
        store.startClock(at: start)
        // Before any park is followed the screen still opens, with no moments under the clock, so
        // the first time Nyx can say why the system will ask and the reminders follow its Continue.
        let park = store.featured(at: .now)
        Task {
            let asks = await AdaptationReminders.status() == .notDetermined
            if !asks { await store.remindAdaptation() }
            store.openAdaptation(park: park, explainsFirst: asks)
        }
    }
    #if DEBUG
    /// `-nyx-watch-screen dark`: the red screen as the eye button opens it, on the park Tonight shows
    /// at the debug minute (`-nyx-watch-shift`). `-nyx-watch-request open | explain`: as a request
    /// opens it, with a clock just started and nothing scheduled, so the system never asks (`explain`:
    /// with Nyx's line up); with `dark` too, the request comes while the screen is already up, at once or
    /// `-nyx-watch-request-after` seconds later (the open screen's own path). Once a launch.
    private func debugTake() -> Bool {
        guard WatchDebug.screen == "dark" || WatchDebug.request != nil else { return false }
        guard !debugOpened else { return true }
        debugOpened = true
        let park = store.featured(at: .now.addingTimeInterval(WatchDebug.clockShift))
        if WatchDebug.screen == "dark" { store.openAdaptation(park: park) }
        if let request = WatchDebug.request {
            if let delay = WatchDebug.requestDelay {
                Task {
                    try? await Task.sleep(for: delay)
                    debugRequest(request, park: park)
                }
            } else {
                debugRequest(request, park: park)
            }
        }
        return true
    }
    private func debugRequest(_ request: String, park: Park?) {
        if store.adaptation == nil { store.debugSet(adaptation: AdaptationClock(start: .now)) }
        store.openAdaptation(park: park, explainsFirst: request == "explain")
    }
    #endif
}
/// The red screen's place, and whether Nyx's line about the wrist taps comes up first.
struct AdaptationCover: Identifiable {
    /// Nil before any place is chosen.
    let park: Park?
    /// The clock runs but the reminders wait: Nyx's line comes first (the permission is undecided).
    /// The open screen takes it once and sets it back (`DarkAdaptationView`).
    var explainsFirst = false
    var id: String { park?.id ?? "" }
}
