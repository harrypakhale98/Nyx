import SwiftUI
import UserNotifications
import WidgetKit

/// Screenshot routes for the watch, DEBUG only (Release always starts on Tonight):
/// `-nyx-watch-screen tonight | milestones | whatsup | week | dark | parks | chooser | credits | complications`
/// `-nyx-watch-state synced | unsynced | polar | samoa | closure | danger | forecastsoff | alertsoff | unchecked | refused | busy | stale | stalebusy | expired | models | fresh-unchecked | fresh-alertsoff`, `-nyx-watch-palette automatic | red | phone | standard`,
/// `-nyx-watch-night 0…6` (Tonight turned to that night with the Crown), `-nyx-watch-adaptation <minutes>`
/// (the adaptation clock started that long ago), `-nyx-watch-info` (the dark-adaptation info sheet), `-nyx-watch-aod` (Always-On, which the simulator cannot show),
/// `-nyx-watch-face` (with `complications`: the full-colour renders alone, unlabelled, for the store frame).
/// `-nyx-watch-ask asking | asked | resending | unreachable | locked`: "Update from iPhone" as if just answered (with `expired` or `unsynced`).
/// `-nyx-watch-shift <hours>`: the app's minute moved that far ahead, to review moments of the night by day.
/// `-nyx-watch-notifications off | on`: the red cover as it is with notifications for Nyx denied, or allowed.
/// `-nyx-watch-request open | explain`: the red cover as Siri or the control opens it, asking the system nothing
/// (with `-nyx-watch-screen dark`: the request comes while the cover is already up; with `-nyx-watch-request-after <seconds>`
/// too, that long after the cover opened, as a request into an open cover arrives).
/// `-nyx-watch-type large | xLarge | xxLarge` (or `-nyx-watch-xxxl`, `-nyx-watch-ax`): a text size the simulator cannot set.
/// States change who is followed, never a score: every night is computed by the real engine.
enum WatchDebug {
    static var screen: String? {
        #if DEBUG
        return argument("-nyx-watch-screen")
        #else
        return nil
        #endif
    }
    static var initialPage: Int { ["milestones": 1, "whatsup": 2, "week": 3][screen ?? ""] ?? 0 }
    static var initialNight: Int {
        #if DEBUG
        return argument("-nyx-watch-night").flatMap(Int.init).map { min(6, max(0, $0)) } ?? 0
        #else
        return 0
        #endif
    }
    /// `-nyx-watch-shift <hours>`: how far the app's one clock (`\.watchNow`) runs ahead, so the
    /// night's moments ("Truly dark now") can be reviewed by day. 0 in Release.
    static var clockShift: TimeInterval {
        #if DEBUG
        return argument("-nyx-watch-shift").flatMap(Double.init).map { $0*3600 } ?? 0
        #else
        return 0
        #endif
    }
    /// `-nyx-watch-hold <seconds>`: the dial's first sweep waits that long, so a recording sees it
    /// start from an empty rim once the app is on screen. 0.12 s, as always, in Release.
    static var revealDelay: Duration {
        #if DEBUG
        return .milliseconds(argument("-nyx-watch-hold").flatMap(Double.init).map { Int($0*1000) } ?? 120)
        #else
        return .milliseconds(120)
        #endif
    }
    /// `-nyx-watch-request open | explain`: the red cover as Siri, the Action button or the control
    /// opens it (`AdaptationRequests`), without asking the system for anything; `explain` with Nyx's
    /// line about the wrist taps up, as the first request shows it. Nil in Release.
    static var request: String? {
        #if DEBUG
        return argument("-nyx-watch-request")
        #else
        return nil
        #endif
    }
    /// `-nyx-watch-request-after <seconds>`: the request (`request`) comes that long after launch, so
    /// a request into a cover already open (`-nyx-watch-screen dark`) takes the path a real one does. Nil in Release.
    static var requestDelay: Duration? {
        #if DEBUG
        return argument("-nyx-watch-request-after").flatMap(Double.init).map { .milliseconds(Int($0*1000)) }
        #else
        return nil
        #endif
    }
    /// `-nyx-watch-notifications off | on`: the reminders' permission read as denied or allowed on the
    /// red screen, for review of what it says and taps then (the simulator cannot deny it before it is
    /// asked, nor allow it without asking). Nil in Release.
    static var reminderPermission: UNAuthorizationStatus? {
        #if DEBUG
        return argument("-nyx-watch-notifications").flatMap { ["off": .denied, "on": .authorized][$0] }
        #else
        return nil
        #endif
    }
    /// `-nyx-watch-info` (with `-nyx-watch-screen dark`): the dark-adaptation info sheet open.
    static var showsInfo: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-nyx-watch-info")
        #else
        return false
        #endif
    }
    /// Screens that are Tonight itself (a page, or the dark-adaptation cover over it).
    static let homeScreens: Set<String> = ["tonight", "milestones", "whatsup", "week", "dark"]
    /// `-nyx-watch-ax`: the largest accessibility text size (the watch simulator cannot set it);
    /// `-nyx-watch-xxxl`: the largest size short of the accessibility sizes;
    /// `-nyx-watch-type large | xLarge | xxLarge`: one of the sizes between.
    struct TypeSize: ViewModifier {
        #if DEBUG
        private static func size(_ name: String) -> DynamicTypeSize? {
            ["large": .large, "xLarge": .xLarge, "xxLarge": .xxLarge][name]
        }
        #endif
        func body(content: Content) -> some View {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-nyx-watch-ax") { content.dynamicTypeSize(.accessibility5) }
            else if ProcessInfo.processInfo.arguments.contains("-nyx-watch-xxxl") { content.dynamicTypeSize(.xxxLarge) }
            else if let size = WatchDebug.argument("-nyx-watch-type").flatMap(Self.size) { content.dynamicTypeSize(size) }
            else { content }
            #else
            content
            #endif
        }
    }
    /// `-nyx-watch-aod`: the wrist-down rendering, for review.
    struct AlwaysOn: ViewModifier {
        func body(content: Content) -> some View {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-nyx-watch-aod") { content.environment(\.isLuminanceReduced, true) } else { content }
            #else
            content
            #endif
        }
    }
    /// `-nyx-watch-scroll bottom | center`: scroll views open at their end, or their middle, to review
    /// what sits below the fold.
    struct ScrollEnd: ViewModifier {
        func body(content: Content) -> some View {
            #if DEBUG
            let anchors: [String: UnitPoint] = ["bottom": .bottom, "center": .center]
            content.defaultScrollAnchor(argument("-nyx-watch-scroll").flatMap { anchors[$0] })
            #else
            content
            #endif
        }
    }
    #if DEBUG
    private static func argument(_ key: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: key), index+1 < args.count else { return nil }
        return args[index+1]
    }
    static func apply(to store: WatchStore) {
        if let palette = argument("-nyx-watch-palette").flatMap(PaletteChoice.init(rawValue:)) { store.palette = palette }
        // Fixture contexts carry no usable forecast, but for the iPhone's own forecast fixtures (`modelsContext`).
        let synced = WatchContext(sent: .now, savedParkIDs: ["jotr", "deva", "grba", "bibe"], homeParkID: "jotr", nightVision: true, forecasts: [:])
        switch argument("-nyx-watch-state") {
        case "unsynced": store.debugSet(context: nil, pinned: nil)
        case "synced": store.debugSet(context: synced, pinned: nil)
        case "polar": store.debugSet(context: synced, pinned: "dena")
        case "samoa": store.debugSet(context: synced, pinned: "npsa")
        case "closure":
            // A fixture closure, for reviewing the line beside the score; it never touches a score.
            let closed = WatchContext(sent: .now, savedParkIDs: synced.savedParkIDs, homeParkID: "jotr", nightVision: true, forecasts: [:],
                                      closures: ["jotr": "Keys View Road closed for repairs through November"])
            // Kept on Joshua Tree, so Tonight shows the closure beside its score (unpinned, Tonight led with the best saved park).
            store.debugSet(context: closed, pinned: "jotr")
        case "alertsoff", "unchecked", "refused", "busy":
            // Why no closure stands beside the score (`WatchContext.alertsNote`), for review: park alerts
            // off in Your privacy, or a park update that covered Death Valley but not Joshua Tree, with
            // the shared key refused for `refused`, and the Park Service busy for `busy`.
            let state = argument("-nyx-watch-state"), off = state == "alertsoff"
            let context = WatchContext(sent: .now, savedParkIDs: synced.savedParkIDs, homeParkID: "jotr", nightVision: true, forecasts: [:],
                                       alertsOff: off, checkedParkIDs: off ? nil : ["deva"], alertsRefusal: state == "refused" ? .shared : nil,
                                       alertsBusy: state == "busy" || state == "refused")
            store.debugSet(context: context, pinned: "jotr")
        case "danger":
            // A danger alert where no closure stands (illustrative words), as the iPhone hands it over
            // (`WatchContext.dangers`), for review of the line under the score; it never touches a score.
            let context = WatchContext(sent: .now, savedParkIDs: synced.savedParkIDs, homeParkID: "jotr", nightVision: true, forecasts: [:],
                                       checkedParkIDs: ["jotr", "deva"], dangers: ["jotr": "Extreme heat. Carry water and avoid hiking after 10 a.m."])
            store.debugSet(context: context, pinned: "jotr")
        case "forecastsoff":
            // Cloud forecasts off on the iPhone: no forecast, and the line names the switch rather than asking to refresh.
            let context = WatchContext(sent: .now, savedParkIDs: synced.savedParkIDs, homeParkID: "jotr", nightVision: true, forecasts: [:],
                                       checkedParkIDs: ["jotr", "deva"], forecastsOff: true)
            store.debugSet(context: context, pinned: "jotr")
        case "stale", "stalebusy":
            // A park update that covered Joshua Tree, kept while the Park Service refuses requests
            // (`MissingInput.stale`): its closure, with the shared key refused for `stale`, or no
            // closure and the Park Service busy for `stalebusy`.
            let refused = argument("-nyx-watch-state") == "stale"
            let context = WatchContext(sent: .now, savedParkIDs: synced.savedParkIDs, homeParkID: "jotr", nightVision: true, forecasts: [:],
                                       closures: refused ? ["jotr": "Keys View Road closed for repairs through November"] : [:],
                                       checkedParkIDs: ["jotr", "deva"], alertsRefusal: refused ? .shared : nil, alertsBusy: true)
            store.debugSet(context: context, pinned: "jotr")
        case "models":
            // The forecast models' range, for review: the iPhone's own "disagree" forecast fixture
            // (`DebugForecasts`, a different spread each night), its ranges worked out by the
            // iPhone's rule (`NightOutlook.of`, `dialRange`) and handed over through
            // `WatchContext.make`, as a paired iPhone would. One of two watch fixtures with clouds,
            // because a range needs a forecast; it changes what the wrist is told, never the engine.
            guard let context = modelsContext(savedParkIDs: synced.savedParkIDs, store: store) else { break }
            store.debugSet(context: context, pinned: "jotr")
        case "fresh-unchecked", "fresh-alertsoff":
            // Why no closure stands beside the score, over a fresh forecast whose models agree (the
            // iPhone's "dry" fixture), for review of the face as it is set with a forecast: a park update
            // that covered Death Valley but not Joshua Tree, or park alerts off in Your privacy.
            let off = argument("-nyx-watch-state") == "fresh-alertsoff"
            guard let context = modelsContext(savedParkIDs: synced.savedParkIDs, store: store, fixture: "dry", alertsOff: off, checkedParkIDs: off ? nil : ["deva"]) else { break }
            store.debugSet(context: context, pinned: "jotr")
        case "expired":
            // A forecast the iPhone sent three days ago: too old to score, so the watch says so.
            let old = Date.now.addingTimeInterval(-3*86400)
            let hours = (0..<48).map { old.timeIntervalSince1970.rounded(.down) + Double($0)*3600 }
            let forecast = Forecast(updated: old, times: hours, clouds: hours.map { _ in nil })
            let compact = CompactForecast(forecast, from: old.addingTimeInterval(-3600), to: .now).map { ["jotr": $0] } ?? [:]
            store.debugSet(context: WatchContext(sent: old, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: true, forecasts: compact), pinned: nil)
        default: break
        }
        let asks: [String: IPhoneAsk.State] = ["asking": .asking, "asked": .asked, "resending": .resending, "unreachable": .unreachable, "locked": .locked]
        if let state = argument("-nyx-watch-ask").flatMap({ asks[$0] }) { store.debugSet(ask: IPhoneAsk(state, at: .now)) }
        if let minutes = argument("-nyx-watch-adaptation").flatMap(Double.init) {
            store.debugSet(adaptation: AdaptationClock(start: .now.addingTimeInterval(-minutes*60)))
        }
    }
    /// The context a paired iPhone would hand over for the "disagree" forecast fixture (or another
    /// `fixture` of `DebugForecasts`), ranges and all (the `models` state, and the previews of every
    /// place the range shows), with what it says about park alerts.
    static func modelsContext(savedParkIDs: [String], store: WatchStore, fixture state: String = "disagree", alertsOff: Bool = false,
                              checkedParkIDs: Set<String>? = nil, now: Date = .now) -> WatchContext? {
        let parks = savedParkIDs.compactMap { store.park($0) }
        guard let fixture = DebugForecasts(state: state, parks: parks, now: now) else { return nil }
        var ranges: [String: [String: ClosedRange<Int>]] = [:]
        for park in parks {
            guard let detail = fixture.details[park.id] else { continue }
            for offset in 0..<7 {
                let evening = park.date(park.currentNight(at: now), addingDays: offset)
                let night = WatchSky.night(park, evening: evening, forecast: fixture.forecasts[park.id], detail: detail, now: now)
                if let range = NightOutlook.of(night, detail: detail, now: now, scoring: ScoreEngine())?.dialRange(basis: night.basis) {
                    ranges[park.id, default: [:]][park.isoDay(night.id)] = range
                }
            }
        }
        return WatchContext.make(savedParkIDs: savedParkIDs, homeParkID: savedParkIDs.first ?? "jotr", nightVision: true, forecasts: fixture.forecasts,
                                 details: fixture.details, ranges: ranges, alertsOff: alertsOff, checkedParkIDs: checkedParkIDs, now: now)
    }
    @MainActor @ViewBuilder static func view(_ screen: String) -> some View {
        switch screen {
        case "parks": ParksList()
        case "chooser": ParkChooser()
        case "credits": WatchCredits()
        case "complications": DebugFeatured { ComplicationReview(park: $0) }
        default: EmptyView()
        }
    }
    #endif
}

#if DEBUG
private struct DebugFeatured<Content: View>: View {
    @Environment(WatchStore.self) private var store
    @ViewBuilder let content: (Park) -> Content
    var body: some View {
        if let park = store.featured(at: .now) ?? store.park("jotr") { content(park) }
    }
}
/// Every complication family of every kind, drawn from the live engine for review, in full colour
/// and then tinted (accented); the face itself is checked on device.
private struct ComplicationReview: View {
    @Environment(WatchStore.self) private var store
    let park: Park
    var body: some View {
        let night = store.tonight(park, at: .now)
        let red = store.nightVision(at: .now)
        let entry = WatchSkyEntry(date: .now, night: night, next: NightMilestone.next(after: .now, in: night.sky), nightVision: red, closure: store.context?.closures[park.id],
                                  danger: store.context?.danger(park), unchecked: WatchContext.closuresUnchecked(park, from: store.context),
                                  cloudsOld: WatchTimeline.cloudsOld(park, forecast: store.context?.cloudForecasts[park.id], detail: store.context?.forecastDetails[park.id], at: .now),
                                  dataDiffers: store.context?.dataDiffers ?? false, forecastsOff: store.context?.forecastsOff ?? false,
                                  spotCloudsOff: store.context?.spotCloudsOff(park) ?? false)
        let moon = MoonEntry(date: .now, park: park, moon: MoonNow(at: .now, park: park, night: park.currentNight(at: .now)), nightVision: red)
        let dark = NextDarkEntry(date: .now, park: park, moment: DarkMoment.next(at: park, now: .now), nightVision: red)
        // Countdowns are drawn for this moment: a live `.currentDate` reference inside an app scroll view
        // never finished its first layout on the watchOS 27 simulator (the widget extension counts down live).
        if ProcessInfo.processInfo.arguments.contains("-nyx-watch-face") {
            // `-nyx-watch-face`: the full-colour renders alone, unlabelled, circular ones clipped to
            // their circles as on a face, for the store's complications frame.
            VStack(spacing: 6) {
                HStack(spacing: 16) {
                    WatchComplicationView(previewFamily: .accessoryCircular, entry: entry).frame(width: 50, height: 50).clipShape(Circle())
                    NextDarkComplicationView(previewFamily: .accessoryCircular, entry: dark, now: .now).frame(width: 50, height: 50).clipShape(Circle())
                }
                WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).frame(height: 56)
                NextDarkComplicationView(previewFamily: .accessoryRectangular, entry: dark, now: .now).frame(height: 56)
                WatchComplicationView(previewFamily: .accessoryInline, entry: entry).frame(height: 20)
            }
            .environment(\.widgetRenderingMode, .fullColor)
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .toolbar(.hidden, for: .navigationBar)
        } else {
            review(entry: entry, moon: moon, dark: dark, red: red)
        }
    }
    @ViewBuilder private func review(entry: WatchSkyEntry, moon: MoonEntry, dark: NextDarkEntry, red: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ProcessInfo.processInfo.arguments.contains("-nyx-watch-tinted") ? [WidgetRenderingMode.accented] : [.fullColor, .accented], id: \.description) { mode in
                    Group {
                        Text(verbatim: mode == .fullColor ? "Full color" : "Tinted").font(.caption2).foregroundStyle(.gray)
                        HStack(spacing: 8) {
                            WatchComplicationView(previewFamily: .accessoryCircular, entry: entry).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                            MoonComplicationView(previewFamily: .accessoryCircular, entry: moon).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                            NextDarkComplicationView(previewFamily: .accessoryCircular, entry: dark, now: .now).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                        }
                        HStack(spacing: 8) {
                            WatchComplicationView(previewFamily: .accessoryCorner, entry: entry).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                            MoonComplicationView(previewFamily: .accessoryCorner, entry: moon).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                            NextDarkComplicationView(previewFamily: .accessoryCorner, entry: dark, now: .now).frame(maxWidth: 50, maxHeight: 50).aspectRatio(1, contentMode: .fit)
                        }
                        WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).frame(height: 60)
                        MoonComplicationView(previewFamily: .accessoryRectangular, entry: moon).frame(height: 60)
                        NextDarkComplicationView(previewFamily: .accessoryRectangular, entry: dark, now: .now).frame(height: 60)
                        WatchComplicationView(previewFamily: .accessoryInline, entry: entry).frame(height: 20)
                        MoonComplicationView(previewFamily: .accessoryInline, entry: moon).frame(height: 20)
                        NextDarkComplicationView(previewFamily: .accessoryInline, entry: dark, now: .now).frame(height: 20)
                    }
                    .environment(\.widgetRenderingMode, mode)
                }
                // Before a place is chosen.
                WatchComplicationView(previewFamily: .accessoryRectangular, entry: WatchSkyEntry(date: .now, night: nil, next: nil, nightVision: red)).frame(height: 50)
                NextDarkComplicationView(previewFamily: .accessoryRectangular, entry: NextDarkEntry(date: .now, park: nil, moment: .none, nightVision: red), now: .now).frame(height: 50)
            }
            // About the title's margin, so no caption sits flush against the screen's edge on 40 mm
            // (the circles give a little there, rather than push the page wider than the screen).
            .padding(.horizontal, 8)
        }
        .navigationTitle(Text(verbatim: "Complications"))
    }
}
#endif
