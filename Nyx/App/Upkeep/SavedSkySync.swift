import ActivityKit
import AppIntents
import BackgroundTasks
import SwiftData
import SwiftUI
import WatchConnectivity
import WidgetKit

/// Brings the widget, the watch, Siri's park list and reminders in line with the saved parks. One
/// per process (owned by `PlanModel`), so two iPad windows never run it twice. It publishes from
/// what is cached first, so unsaving a park or switching shower reminders off takes effect at once
/// even on a weak signal, then again once fresh forecasts arrive. A change made while a run is under
/// way is never dropped: the run goes again when it ends.
@MainActor final class SavedSkySync {
    static let refreshTask="com.harrypakhale.nyx.refresh"
    private var running=false
    /// A run asked for while one was under way: it goes when that one ends. Publish-only (no
    /// request) and background only if every run asked for was.
    private var again:(publishOnly:Bool,background:Bool)?
    /// The saved parks, once a window has read them (or, in a background launch, from the widget's snapshot).
    private(set) var parkIDs:[String]?
    /// The palette the widget's Moon pictures are drawn in; the window keeps it current.
    var palette=NyxPalette(nightVision:false,highContrast:false)
    /// Whether the watch's "Update from iPhone" is answered with this model yet (`listenToWatch`).
    private var listening=false
    /// The places Home Screen widgets and the Tonight control are set to, as the last run read them (`widgetPlaces`).
    private var widgetIDs:[String]?
    /// The places Moon widgets are set to (`widgetPlaces`): they need their Moon pictures, not forecasts.
    private var moonWidgetIDs:[String]=[]
    /// When the night of a Tonight control in Control Center next turns over, over the coming two
    /// days, as the last run read the controls (`scheduleRefresh`). Empty with no such control.
    private static var controlTurnovers:[Date]=[]
    /// What the widget, the watch and reminders were last handed, as `FollowedData` sees it.
    private var published:FollowedData?
    /// A republish waiting for changes made outside a run to settle (`noteChange`).
    private var settling:Task<Void,Never>?
    /// Something changed in the model while a run was under way (`noteChange`).
    private var changedDuringRun=false
    /// Writes the widgets' snapshot off the main actor, in the order asked.
    private let writer=SnapshotWriter()
    /// The watch session is set up at launch, as WatchConnectivity asks, so a watch's request that
    /// launched Nyx in the background is heard; it is answered once a run knows the model.
    init() { if DebugScenario.screen == nil, WatchBridge.isAvailable { WatchBridge.shared.activate() } }

    /// A window's run (the main window's `RootView`, or Assistive Access's): its saved spots and parks
    /// as the store holds them now. However many windows ask, the work is done once per process.
    func update(_ model:PlanModel,saved:[SavedPark],spots:[SavedSpot]) async {
        model.setSpots(spots)
        await update(model,parkIDs:saved.map(\.parkID))
    }
    /// `background`: a run iOS gave about 30 seconds (`backgroundRefresh`). `publishOnly`: what is
    /// cached is published again with no request (`republish`).
    func update(_ model:PlanModel,parkIDs ids:[String]?=nil,background:Bool=false,publishOnly:Bool=false) async {
        guard DebugScenario.screen == nil else { return }
        Self.loadSpotsIfNeeded(model)
        listenToWatch(model)
        // When the store could not open, the windows read their saved parks from an empty stand-in.
        // That empty list must never reach the widget, the watch or reminders: the parks of the last
        // snapshot stay, and their forecasts keep being refreshed.
        if model.journalUnavailable { if parkIDs == nil { parkIDs=SharedSettings.read()?.parks.map(\.id) } }
        else if let ids { parkIDs=ids }
        guard parkIDs != nil else { return }
        guard !running else {
            again=(publishOnly:(again?.publishOnly ?? true) && publishOnly,background:(again?.background ?? true) && background)
            return
        }
        running=true
        // What follows a run goes within this call, never in a task of its own, so the caller's
        // await (and the background time it holds) covers it.
        var step=(publishOnly:publishOnly,background:background)
        while true {
            changedDuringRun=false
            await runOnce(model,background:step.background,publishOnly:step.publishOnly)
            var queued=again
            again=nil
            // Something a followed place shows changed during the run without being handed over (a
            // park's page asking for its smoke while alerts were read): it follows from the cache.
            if queued == nil, followedData(model) != published { queued=(publishOnly:true,background:step.background) }
            if let next=Self.followUp(queued,cancelled:Task.isCancelled) { step=next; continue }
            running=false
            let changed=changedDuringRun
            changedDuringRun=false
            // A change made during the run at a place followed only by a Live Activity: it catches up from the cache.
            if changed, !FieldActivities.Item.activities.isEmpty { await Self.refreshFollowed(model) }
            return
        }
    }
    /// One run of `update`, for the saved parks as they are now.
    private func runOnce(_ model:PlanModel,background:Bool,publishOnly:Bool) async {
        guard let current=parkIDs else { return }
        // A widget set to a park is followed as a saved park is: its clouds are fetched and carried.
        var controls:[String]?
        if !publishOnly || widgetIDs == nil {
            let places=await Self.widgetPlaces()
            widgetIDs=places.followed; moonWidgetIDs=places.moons
            controls=Self.controlPlaces(places.controls,saved:current)
        }
        // A followed world catalogue place (`wd:`) resolves only once the catalogue is read; it is
        // never dropped from the widget, the watch or reminders for having been asked too early.
        if followedIDs(model).contains(where:{ $0.hasPrefix(Park.catalogPrefix) }) { await model.catalogReady() }
        // "Tonight" as of now, even in a background launch whose model last looked at the clock hours ago.
        model.tick()
        if let controls { Self.controlTurnovers=await Self.turnovers(controls,model) }
        // Never a snapshot from before the launch's cache reads land (`PlanModel.cachesPending`).
        await model.cachesReady()
        let parks=current.compactMap { model.park($0) }
        await publish(model,parks)
        if publishOnly { return }
        // The widget and reminders need only forecasts; park alerts follow once they are done,
        // so a quick visit still leaves both up to date. Every followed place's clouds are asked
        // for: the starting park and Tonight's answer abroad too, which the parks' request leaves out.
        let started=ContinuousClock.now
        await model.refreshForecasts(watching:followed(model))
        // A followed night's Live Activity follows the new forecast: with the widget when that is
        // published again, else on its own (a night can be followed at a place nothing else follows).
        if again == nil, followedData(model) != published { await publish(model,parks) }
        else { await Self.refreshFollowed(model) }
        // In the background, alerts wait for the next run when time is up or the forecasts were
        // slow, and ask for one page only; the next refresh was already requested.
        if background, Task.isCancelled || ContinuousClock.now-started>Self.alertsAfter { return }
        let marks=Self.marks(model)
        await model.refreshParkUpdates(parks,alertPages:background ? 1 : ParkStore.alertPages)
        // A new or lifted closure or danger alert, or a park's first check, reaches the widget's snapshot
        // (and the watch) without waiting for the next refresh. Reminders too: a pending one names the
        // closure (or stops naming it) before it fires.
        if again == nil, Self.marks(model) != marks {
            // What is published is what the snapshot was built from: a change landing during the write is still seen as new.
            let data=followedData(model), snapshot=await writeSnapshot(model,parks); pushWatch(model); published=data; await Self.refreshFollowed(model)
            await remind(model,snapshot)
        }
        Self.scheduleRefresh()
    }
    /// The run that follows one that ends with `queued` asked for meanwhile. A run cut short
    /// (background time ran out, its window closed) starts no new requests: the next opening of Nyx
    /// runs them. What was queued is still published from the cache, though, as a republish asks:
    /// switching "Smoke and haze" off during a run must not leave the widget and the watch with the
    /// old scores until then.
    nonisolated static func followUp(_ queued:(publishOnly:Bool,background:Bool)?,cancelled:Bool)->(publishOnly:Bool,background:Bool)? {
        guard let queued else { return nil }
        return cancelled ? (publishOnly:true,background:queued.background) : queued
    }
    /// The system's background refresh: saved-park clouds (and alerts when due), the widget's
    /// snapshot, the watch and reminders, then the next request (`scheduleRefresh`). Same hosts and
    /// the same requests as in the app; nothing about the person is sent.
    /// iOS allows about 30 seconds: the run stops at `backgroundBudget`, and the next request is
    /// made first, so a run cut short still leaves one.
    func backgroundRefresh(_ model:PlanModel) async {
        Self.scheduleRefresh()
        // Nothing outside the app shows a forecast: no request at all (each parks request is 63 of
        // Open-Meteo's counted calls). The next open refreshes as usual.
        guard await Self.anythingOutsideTheApp() else { return }
        if parkIDs == nil { parkIDs=SharedSettings.read()?.parks.map(\.id) }
        model.tick()
        await Self.run(within:Self.backgroundBudget) {
            await self.update(model,background:true)
            // A followed night's Live Activity catches up too: its next moment, or its end at dawn.
            if !Task.isCancelled { await Self.refreshFollowed(model) }
        }
        // The Tonight control has no timeline: Control Center asks for its value only when Nyx
        // reloads it. Every run does, so after sunrise it names the coming night even when the
        // snapshot is unchanged. The next request again, now that this run has read the controls.
        ControlCenter.shared.reloadControls(ofKind:WidgetSelection.controlKind)
        Self.scheduleRefresh()
    }
    /// Whether a background refresh has anyone to serve: reminders, a Nyx widget, the Tonight
    /// control, a followed night's Live Activity or the watch. Unsure counts as yes (a widget or
    /// control list that cannot be read, a watch session not yet active), so a person who relies on
    /// one never misses a refresh.
    static func anythingOutsideTheApp() async -> Bool {
        if UserDefaults.standard.bool(forKey:"notificationsEnabled") { return true }
        if !FieldActivities.Item.activities.isEmpty { return true }
        if !GoingNights.shared.nights.isEmpty { return true }
        if WCSession.isSupported() {
            let session=WCSession.default
            if session.activationState != .activated || (session.isPaired && session.isWatchAppInstalled) { return true }
        }
        let widgets=try? await WidgetCenter.shared.currentConfigurations()
        let controls=try? await ControlCenter.shared.currentControls()
        return showsTonight(widgets:widgets?.count,controls:controls?.map(\.kind))
    }
    /// Whether a Nyx widget or the Tonight control is in place, from what the system lists: the
    /// number of widgets and the kinds of Nyx's controls, nil when a list could not be read (which
    /// counts as yes). Night vision and field mode show no forecast, so those controls alone do not count.
    nonisolated static func showsTonight(widgets:Int?,controls:[String]?)->Bool {
        guard let widgets, let controls else { return true }
        return widgets>0 || controls.contains(WidgetSelection.controlKind)
    }
    /// Brings followed nights' Live Activities up to date with what Nyx knows now: each night's
    /// score and band from the latest forecasts, and its park's closure or danger alert once alerts are read.
    static func refreshFollowed(_ model:PlanModel) async {
        await FieldActivities.refresh(nightVision:SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey)) { attributes in
            guard let park=model.park(attributes.parkID) else { return nil }
            return FieldActivities.Now(night:model.night(park,on:attributes.nightID ?? park.evening(attributes.dusk)),closure:model.closure(park),
                                       danger:model.danger(park),closureKnown:model.enrichments[park.id] != nil)
        }
    }
    static let backgroundBudget:Duration = .seconds(20)
    /// Forecasts slower than this leave park alerts to the next background run.
    static let alertsAfter:Duration = .seconds(10)
    /// Runs `work`, cancelling it once `limit` has passed. True when it finished in time.
    @discardableResult static func run(within limit:Duration,_ work:@escaping @MainActor @Sendable ()async->Void) async -> Bool {
        await withTaskGroup(of:Bool.self) { group in
            group.addTask { await work(); return true }
            group.addTask { try? await Task.sleep(for:limit); return false }
            let finished=await group.next() ?? false
            group.cancelAll()
            return finished
        }
    }
    /// Asks iOS for the next background refresh (iOS decides when): about six hours from now, or
    /// sooner a little after a Tonight control's night turns over at sunrise (`refreshDelay`).
    static func scheduleRefresh(now:Date = .now) {
        let request=BGAppRefreshTaskRequest(identifier:refreshTask)
        request.earliestBeginDate=now.addingTimeInterval(refreshDelay(now:now,turnovers:controlTurnovers))
        // Unavailable in the simulator and when Background App Refresh is off; the app then refreshes on open.
        try? BGTaskScheduler.shared.submit(request)
    }
    nonisolated static let refreshInterval:TimeInterval=6*3600
    /// How long until the next background refresh: `refreshInterval`, or ten minutes past the next of
    /// `turnovers` (when a Tonight control's night turns over) when that is sooner. Never under a
    /// quarter of an hour, so saved parks whose sunrises fall close together share one refresh.
    nonisolated static func refreshDelay(now:Date,turnovers:[Date])->TimeInterval {
        guard let next=turnovers.filter({ $0>now }).min() else { return refreshInterval }
        return min(refreshInterval,max(15*60,next.timeIntervalSince(now)+10*60))
    }
    /// When the nights at `places` (`controlPlaces`) turn over, over the two days from `now`. A world
    /// catalogue place resolves only once the catalogue is read: it is waited for, so a control set to
    /// one is refreshed after its sunrise as any other, even in a cold background launch.
    static func turnovers(_ places:[String],_ model:PlanModel,now:Date = .now) async -> [Date] {
        if places.contains(where:{ $0.hasPrefix(Park.catalogPrefix) }) { await model.catalogReady() }
        return places.compactMap { model.park($0) }.flatMap { $0.nightTurnovers(from:now,to:now.addingTimeInterval(2*86400)) }
    }
    /// The places the Tonight controls' nights come from, once each: the place each is set to (nil:
    /// none, so the darkest of the saved places).
    nonisolated static func controlPlaces(_ controls:[String?],saved:[String])->[String] {
        var seen=Set<String>()
        return controls.flatMap { $0.map { [$0] } ?? saved }.filter { seen.insert($0).inserted }
    }
    /// The places whose forecasts and closures the widget, the watch and reminders carry, in order and
    /// once each: the saved places, the starting park, Tonight's answer on this iPhone, the places
    /// Apple Watch asked for (its kept park and its complications'), then the parks widgets and the
    /// Tonight control are set to, then the places of nights kept as going (their forecasts are
    /// what a fall is measured on). Every surface that shows one of them scores it from the same data.
    nonisolated static func followedIDs(saved:[String],home:String,tonight:String?,watch:[String],widgets:[String],going:[String]=[])->[String] {
        var seen=Set<String>()
        return (WatchContext.followed(saved:saved,home:home,tonight:tonight,watch:watch)+widgets+going).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    func followedIDs(_ model:PlanModel)->[String] {
        Self.followedIDs(saved:parkIDs ?? [],home:model.homeID,tonight:model.tonightPick,watch:WatchBridge.requestedParkIDs,widgets:widgetIDs ?? [],
                         going:GoingNights.shared.nights.map(\.parkID))
    }
    func followed(_ model:PlanModel)->[Park] { followedIDs(model).compactMap { model.park($0) } }
    func followedData(_ model:PlanModel)->FollowedData {
        FollowedData(ids:followedIDs(model),forecasts:model.forecasts,details:model.details,closures:Self.closures(model),aurora:model.aurora?.updated,
                     dangers:Self.dangers(model),checked:Self.checkedIDs(model),tonight:model.tonightPick,tonightNight:model.tonightPick == nil ? nil : model.tonightPickNight)
    }
    /// The parks the Tonight's sky widgets and the Tonight control are set to (`followed`: their
    /// clouds are fetched and carried), and those the Moon widgets are set to (`moons`: their Moon
    /// pictures are drawn, and no forecast is needed). Empty when none is set or the system cannot
    /// say (a "darkest saved park" widget follows the saved parks anyway). `controls`: each Tonight
    /// control in Control Center by the place it is set to (nil: the darkest saved place).
    static func widgetPlaces() async -> (followed:[String],moons:[String],controls:[String?]) {
        guard DebugScenario.screen == nil else { return ([],[],[]) }
        let widgets=(try? await WidgetCenter.shared.currentConfigurations()) ?? []
        let controls=((try? await ControlCenter.shared.currentControls()) ?? []).filter { $0.kind == WidgetSelection.controlKind }
        let chosen=controls.map { $0.configurationIntent(of:TonightControlIntent.self)?.park?.id }
        return (widgets.compactMap { $0.widgetConfigurationIntent(of:TonightWidgetIntent.self)?.park?.id } + chosen.compactMap { $0 },
                widgets.compactMap { $0.widgetConfigurationIntent(of:MoonWidgetIntent.self)?.park?.id },chosen)
    }
    /// Forecasts, smoke, summit layers, closures or the followed places changed in the model. A run
    /// hands over its own changes; outside one (a pull to refresh on Tonight or Parks, a park's page
    /// asking for its smoke and summit layers, a new answer on Tonight) the widget, the watch and
    /// reminders follow from the cache once the changes settle, when anything a followed place
    /// shows is new. Never a request.
    /// A night can be followed at any place, not only a followed one: when nothing the widget shows
    /// changed, the Live Activities are still brought up to date (each is updated only if it changed).
    func noteChange(_ model:PlanModel) {
        guard DebugScenario.screen == nil else { return }
        guard !running else { changedDuringRun=true; return }
        settling?.cancel()
        settling=Task { [weak self, weak model] in
            try? await Task.sleep(for:Self.settleDelay)
            guard !Task.isCancelled, let self, let model else { return }
            guard !self.running else { self.changedDuringRun=true; return }
            if self.parkIDs != nil, self.followedData(model) != self.published { await self.republish(model) }
            else if !FieldActivities.Item.activities.isEmpty { await Self.refreshFollowed(model) }
        }
    }
    static let settleDelay:Duration = .seconds(1.5)
    /// Every park's closure from the last park update, not only the saved parks': a widget or the
    /// control can be set to any park, and following a night works for any park.
    private static func closures(_ model:PlanModel)->[String:String] {
        Dictionary(model.parks.compactMap { park in model.closure(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
    }
    /// What a park update can change that the widget, the watch and reminders say (`ParkUpdateMarks`).
    static func marks(_ model:PlanModel)->ParkUpdateMarks {
        ParkUpdateMarks(closures:closures(model),dangers:dangers(model),checked:checkedIDs(model))
    }
    /// The parks the last park update covered (any of them, as `closures`: a widget can be set to one not
    /// saved): where neither widget nor watch says "not checked".
    private static func checkedIDs(_ model:PlanModel)->Set<String> {
        Set(model.parks.filter { $0.nps != nil && model.enrichments[$0.id] != nil }.map(\.id))
    }
    /// Each park's danger alert where it has no closure, worded as beside the score (`AlertRanking.danger`), for Apple Watch and the widgets.
    private static func dangers(_ model:PlanModel)->[String:String] {
        Dictionary(model.parks.compactMap { park in
            model.enrichments[park.id].flatMap { AlertRanking.danger($0.alerts) }.map { (park.id,$0.displayTitle(park:park)) }
        },uniquingKeysWith:{ first,_ in first })
    }
    /// Writes the snapshot (off the main actor, in order: `SnapshotWriter`) and, once written and only
    /// when it says something new (or new Moon pictures were drawn), reloads the widgets and the
    /// Tonight control once and refreshes the Smart Stack's hints.
    @discardableResult private func writeSnapshot(_ model:PlanModel,_ parks:[Park],moonsDrawn:Bool=false) async -> SavedSkySnapshot {
        let snapshot=Self.snapshot(model,parks:parks,followed:followed(model))
        if await writer.write(snapshot) || moonsDrawn {
            WidgetCenter.shared.reloadAllTimelines()
            ControlCenter.shared.reloadControls(ofKind:WidgetSelection.controlKind)
            // The Smart Stack's dusk hints come from the same snapshot; a timeline reload alone may not refresh them.
            WidgetCenter.shared.invalidateRelevance(ofKind:WidgetSelection.kind)
        }
        return snapshot
    }
    /// The snapshot as it is written, with what the model knows beside the forecasts.
    static func snapshot(_ model:PlanModel,parks:[Park],followed:[Park])->SavedSkySnapshot {
        var snapshot=snapshot(parks:parks,followed:followed,bundled:model.parks,forecasts:model.forecasts,details:model.details,closures:closures(model),closuresUpdated:model.alertsUpdated)
        // Which parks the last park update covered (any of them, as `closures`: a widget can be set to
        // one not saved), and the cloud forecasts switches: what a widget says beside the score when
        // closures are not known, or why a forecast is old.
        let checked=checkedIDs(model)
        snapshot.checkedParkIDs=model.parks.map(\.id).filter(checked.contains)
        snapshot.forecastsOff=model.weatherEnabled ? nil : true
        snapshot.spotForecastsOff=model.spotForecastsEnabled ? nil : true
        // Each park's danger alert where no closure stands, as the watch is handed it: a widget's note (`FaceNote.danger`).
        snapshot.dangers=dangers(model)
        return snapshot
    }
    /// The widgets' snapshot: the saved places (which "darkest saved place" weighs and reminders
    /// read), with the forecasts and detail of every followed place, so a widget or the control set
    /// to a park that is not saved scores it from the same forecast the app does. Saved spots and
    /// world places carry their usual clouds from the grid, which the widgets do not bundle.
    /// `bundled`: every one of the 63 parks also carries its clouds and what its score reads of the
    /// detail (`scoring`), followed or not: a widget or the control newly set to a park is read by
    /// the app only on its next run (`widgetPlaces`), and until then must not score without a
    /// forecast the app has. About 12 KB a park, 0.8 MB for all 63 (about 30 ms to decode on a Mac).
    nonisolated static func snapshot(parks:[Park],followed:[Park],bundled:[Park]=[],forecasts:[String:Forecast],details:[String:ForecastDetail],
                                     closures:[String:String],closuresUpdated:Date?=nil)->SavedSkySnapshot {
        let ids=Set((parks+followed).map(\.id))
        var carried=forecasts.filter { ids.contains($0.key) }, detail=details.filter { ids.contains($0.key) }
        for park in bundled where !ids.contains(park.id) {
            carried[park.id]=forecasts[park.id]
            detail[park.id]=details[park.id].flatMap { scoring($0,summit:park.aboveInversion == true) }
        }
        return SavedSkySnapshot(parks:parks,forecasts:carried,details:detail,closures:closures,
                                usualClouds:CloudClimate.shared.carriedMonths(for:parks+followed),closuresUpdated:closuresUpdated)
    }
    /// Only what `NightPlanner.night` reads of a park's detail: the three models' clouds (which break
    /// ties), the aerosol (smoke) and, at a summit above the inversion, its mid and high cloud. Nil
    /// with none of them. Wind, cold, dew and particulates are shown only in the app and reminders.
    nonisolated static func scoring(_ detail:ForecastDetail,summit:Bool)->ForecastDetail? {
        func keep(_ series:HourlySeries?,_ keys:[String])->HourlySeries? {
            guard let series else { return nil }
            let values=series.values.filter { keys.contains($0.key) }
            return values.isEmpty ? nil : HourlySeries(updated:series.updated,times:series.times,values:values)
        }
        let trimmed=ForecastDetail(models:keep(detail.models,ForecastDetail.modelKeys),layers:summit ? keep(detail.layers,["cloud_cover_mid","cloud_cover_high"]) : nil,
                                   air:keep(detail.air,["aerosol_optical_depth"]))
        return trimmed.models == nil && trimmed.layers == nil && trimmed.air == nil ? nil : trimmed
    }
    /// Publishes what is cached again, with no request: after a change that alters scores without
    /// new data (switching "Smoke and haze" off).
    /// One run at a time, as any update: a republish asked for during a run follows it.
    func republish(_ model:PlanModel) async {
        guard parkIDs != nil else { return }
        await update(model,publishOnly:true)
    }
    /// Hands Apple Watch the saved parks (or, with the journal unavailable, the last snapshot's),
    /// the starting park, clouds, smoke and summit layers, closures and the models' ranges. Nothing is
    /// worked out where no watch can pair (iPad); the ranges, which score each followed park's week
    /// again, only once a paired watch with Nyx is known (until then the bridge asks for them when
    /// one is); nothing is sent when nothing changed since the last hand-over or no watch is paired.
    /// Saved spots and world catalogue places travel whole (`WatchContext.places`): the watch bundles neither.
    /// `watchSeen`: the bridge has just seen a paired watch with Nyx, so the ranges are worked out
    /// whatever the session reported a moment ago (and the bridge is never asked to call back again).
    func pushWatch(_ model:PlanModel,watchSeen:Bool=false) {
        Self.loadSpotsIfNeeded(model)
        listenToWatch(model)
        // A background launch (Control Center's night vision, a watch's request) pushes before any
        // update has run: the saved parks the widgets last had stand in, as in `answerWatch`.
        if parkIDs == nil { parkIDs=SharedSettings.read()?.parks.map(\.id) }
        guard let ids=parkIDs, WatchBridge.isAvailable else { return }
        let asked=WatchBridge.requestedParkIDs
        // A followed catalogue place goes to the watch whole, so the catalogue must be read first:
        // until then the hand-over waits rather than leaving the place out.
        if !model.catalogIsReady, (ids+[model.homeID]+(model.tonightPick.map { [$0] } ?? [])+asked).contains(where:{ $0.hasPrefix(Park.catalogPrefix) }) {
            Task { [weak self, weak model] in
                await model?.catalogReady()
                if let self, let model { self.pushWatch(model,watchSeen:watchSeen) }
            }
            return
        }
        // Tonight's answer and the watch's own places travel only when this iPhone knows them.
        // Only while the night it was picked for is still tonight there (`PlanModel.tonightPick`).
        let tonight=model.tonightPick.flatMap { model.park($0)?.id }, watchIDs=asked.filter { model.park($0) != nil }
        let all=WatchContext.followed(saved:ids,home:model.homeID,tonight:tonight,watch:watchIDs)
        let bridge=WatchBridge.shared, watch=watchSeen || bridge.hasWatchApp
        let ranges:[String:[String:ClosedRange<Int>]]?=watch ? Self.modelRanges(model,ids:all) : nil
        // Always handed over: the bridge keeps it only when it cannot send now (no ranges yet, or the
        // watch turned out unpaired after all), and runs it once a watch with Nyx is there.
        let complete:@MainActor @Sendable ()->Void={ [weak self, weak model] in if let self, let model { self.pushWatch(model,watchSeen:true) } }
        bridge.push(savedParkIDs:ids,homeParkID:model.homeID,tonightParkID:tonight,tonightNight:tonight == nil ? nil : model.tonightPickNight,watchParkIDs:watchIDs,forecasts:model.forecasts,details:model.details,closures:Self.closures(model),
                    aboveInversion:Set(model.parks.filter { $0.aboveInversion == true }.map(\.id)),ranges:ranges,
                    places:all.compactMap { model.park($0) }.filter { $0.isSavedSpot || $0.isCatalogPlace },aurora:model.aurora,
                    // At dusk's place for the wrist: the chosen town or starting park, never where you are
                    // (location stays on this iPhone), so the two turn together except while Near me has found you.
                    dusk:NightVisionDusk.startingPoint(model),
                    // The parks the last park update covers, so the wrist says "Access not checked" for the rest, as here.
                    checkedParkIDs:Self.checkedIDs(model),
                    // A key the Park Service refused is named there too, rather than "Access not checked",
                    // and so are alerts the Park Service is too busy to give.
                    alertsRefusal:model.alertsRefusal,alertsBusy:model.alertsBusy,
                    // A danger alert stands under the score where no closure does, as here and on Vision Pro.
                    dangers:Self.dangers(model),complete:complete)
        if watch { pushWatchMoons(model) }
    }
    /// The places whose Moons the watch is handed (`WatchMoons.places`); none without a watch with Nyx.
    private func watchMoonPlaces(_ model:PlanModel)->[Park] {
        guard WatchBridge.isAvailable, WatchBridge.shared.hasWatchApp, let ids=parkIDs else { return [] }
        let tonight=model.tonightPick.flatMap { model.park($0)?.id }
        return WatchMoons.places(watch:WatchBridge.requestedParkIDs,saved:ids,home:model.homeID,tonight:tonight).compactMap { model.park($0) }
    }
    /// Hands Apple Watch the widgets' Moon pictures for the nights it shows (`WatchMoons`): only the
    /// ones already drawn (`renderWidgetMoons`), shrunk off the main actor, and only when the set of
    /// pictures differs from the one last sent, so most hand-overs cost a few file checks.
    private func pushWatchMoons(_ model:PlanModel) {
        let places=watchMoonPlaces(model).map { park in
            (id:park.id,nights:(0..<WatchMoons.nights).map { park.evening(park.date(model.tonight(park),addingDays:$0)) })
        }
        let files=places.flatMap { place in place.nights.compactMap { night in SharedSettings.moonImage(park:place.id,night:night).map { (WatchMoons.key(park:place.id,night:night),$0) } } }
        let keys=files.map(\.0).joined(separator:",")
        guard !files.isEmpty, WatchBridge.shared.needsMoons(keys) else { return }
        // Stamped now, before the work: if two sets cross on the way, the watch keeps the later one.
        let pictures=Dictionary(files,uniquingKeysWith:{ first,_ in first }), made=Date.now
        Task.detached(priority:.utility) {
            let moons=WatchMoons.pack(places,sent:made) { id,night in
                pictures[WatchMoons.key(park:id,night:night)].flatMap { try? Data(contentsOf:$0) }.flatMap { WatchMoons.shrink($0) }
            }
            if let moons { WatchBridge.shared.send(moons:moons,keys:keys) }
        }
    }
    /// A launch with no window yet (a background refresh, a watch's request, Control Center) has had
    /// no window hand the model its saved spots (`RootView`): they are read from the store here, so a
    /// followed spot keeps its place in the widget, the watch and reminders. Windows keep them current after.
    /// With the store unopened there is nothing to read: the spots the last snapshot holds stand in, so a
    /// followed spot is not dropped from it for good.
    static func loadSpotsIfNeeded(_ model:PlanModel) {
        if model.journalUnavailable, model.spots.isEmpty, DebugScenario.screen == nil {
            let kept=SharedSettings.read()?.parks.filter(\.isSavedSpot) ?? []
            if !kept.isEmpty { model.setSpots(places:kept) }
            return
        }
        guard model.spots.isEmpty, !model.journalUnavailable, DebugScenario.screen == nil, let container=JournalAccess.container,
              let records=try? container.mainContext.fetch(FetchDescriptor<SavedSpot>()), !records.isEmpty else { return }
        model.setSpots(records)
    }
    /// Answers Apple Watch's "Update from iPhone" with this model from now on (once per process).
    func listenToWatch(_ model:PlanModel) {
        guard !listening, DebugScenario.screen == nil, WatchBridge.isAvailable else { return }
        listening=true
        WatchBridge.shared.listen { [weak self, weak model] in
            guard let self, let model else { return }
            Task { await self.answerWatch(model) }
        }
    }
    /// The watch asked for its context: the same run as opening Nyx (saved parks' clouds when
    /// forecasts are on, then the widget, the watch and reminders), with the hand-over sent even if
    /// unchanged (`WatchBridge` cleared its record). Woken in the background by the request, the
    /// run asks iOS for time and keeps to `backgroundBudget`, as a background refresh does, or to
    /// a little less than the time iOS gives. Should that time run out first, the run is cancelled
    /// and the time handed back at once, so iOS never ends Nyx for keeping it.
    func answerWatch(_ model:PlanModel) async {
        if parkIDs == nil { parkIDs=SharedSettings.read()?.parks.map(\.id) }
        let app=UIApplication.shared
        guard app.applicationState == .background else { await update(model); return }
        let time=BackgroundTime { app.endBackgroundTask($0) }
        time.began(app.beginBackgroundTask(withName:"Update Apple Watch") { time.expire() })
        let budget=Self.budget(remaining:app.backgroundTimeRemaining)
        let run=Task { _=await Self.run(within:budget) { await self.update(model,background:true) } }
        time.run=run
        await run.value
        time.end()
    }
    /// `backgroundBudget`, or three seconds short of the background time iOS has left when that is less.
    static func budget(remaining:TimeInterval)->Duration {
        let most=Double(backgroundBudget.components.seconds)
        return .seconds(max(1,min(most,remaining-3)))
    }
    /// The forecast models' range each followed park's dial shows for the week the watch shows
    /// (tonight and six more), keyed by park-local day: only where the iPhone draws one, so only
    /// for parks with forecast detail. Read from the model's outlook cache, which the park page
    /// and the river fill anyway.
    static func modelRanges(_ model:PlanModel,ids:[String])->[String:[String:ClosedRange<Int>]] {
        var ranges:[String:[String:ClosedRange<Int>]]=[:]
        for id in Set(ids) where model.forecasts[id] != nil && model.details[id] != nil {
            guard let park=model.park(id) else { continue }
            for offset in 0..<7 {
                let night=model.night(park,on:park.date(model.tonight(park),addingDays:offset))
                if let range=CelestialGauge.modelRange(model.outlook(night),basis:night.basis) { ranges[id,default:[:]][park.isoDay(night.id)]=range }
            }
        }
        return ranges
    }
    private func publish(_ model:PlanModel,_ parks:[Park]) async {
        // The watch's places too (its kept place, the starting park…), so it is handed the same Moon,
        // and the places widgets are set to (`widgetIDs`, `moonWidgetIDs`), so one set to an unsaved park shows it too.
        var drawnFor=Set<String>()
        let widgetParks=((widgetIDs ?? [])+moonWidgetIDs).compactMap { model.park($0) }
        let moonsDrawn=await renderWidgetMoons(model,(parks+watchMoonPlaces(model)+widgetParks).filter { drawnFor.insert($0.id).inserted })
        // Taken as the snapshot is built (before its write suspends), so a change that lands during
        // the write still differs from `published` and is republished when this run ends.
        let data=followedData(model)
        let snapshot=await writeSnapshot(model,parks,moonsDrawn:moonsDrawn)
        // Siri's suggested parks for the App Shortcuts phrases start with the saved ones.
        NyxShortcuts.updateAppShortcutParameters()
        pushWatch(model)
        published=data
        // A followed night's Live Activity says what the widget now says, on every path that publishes.
        await Self.refreshFollowed(model)
        await remind(model,snapshot)
        // The nights kept as going are checked against what was just published.
        await GoingWatch.check(model)
    }
    /// Reminders planned from the snapshot just written: the nights, smoke, layers, closures and danger
    /// alerts the widget shows, so a reminder never says less than the park page.
    private func remind(_ model:PlanModel,_ snapshot:SavedSkySnapshot) async {
        let defaults=UserDefaults.standard
        guard defaults.bool(forKey:"notificationsEnabled") else { return }
        let today=model.today, showers=defaults.object(forKey:"showerReminders") as? Bool ?? true
        let nights=await Task.detached(priority:.utility) { snapshot.nights(from:today,count:14) }.value
        // Reminders may have been switched off while the nights were computed.
        if defaults.bool(forKey:"notificationsEnabled") {
            await NotificationScheduler().reschedule(nights:nights,showers:showers,details:snapshot.details ?? [:],closures:snapshot.closures,dangers:snapshot.dangers ?? [:])
        }
    }
    /// The next week's Moons for each saved park, drawn once each for the widgets, so a widget left
    /// for a week without Nyx being opened still shows the real Moon; past that, its vector Moon.
    static let moonNights=7
    /// True when a picture was drawn that the widgets have not seen. Drawn only with Nyx on
    /// screen: the Moon is a Metal shader, which a background run may not use (a failed draw would
    /// leave a blank picture in place of that night's Moon). One picture at a time, letting the
    /// screen draw in between; a picture that comes back empty is not kept.
    @discardableResult private func renderWidgetMoons(_ model:PlanModel,_ parks:[Park]) async -> Bool {
        let engine=AstronomyEngine()
        var drawn=false
        let visible=UIApplication.shared.applicationState != .background
        // Drawn in starlight: the widget turns its own pictures red in night vision, so a picture
        // drawn red would stay red once night vision is off.
        let neutral=NyxPalette(nightVision:false,highContrast:palette.highContrast)
        var keep=Set<String>()
        for park in parks {
            for offset in 0..<Self.moonNights {
                let night=model.night(park,on:park.date(model.tonight(park),addingDays:offset))
                guard let url=SharedSettings.moonImageURL(park:park.id,night:night.id) else { continue }
                keep.insert(url.lastPathComponent)
                guard visible, !FileManager.default.fileExists(atPath:url.path) else { continue }
                await Task.yield()
                // Cut to the disc: its glow reaches past the frame and would end in a faint square.
                // The widget draws the glow around it (`WidgetMoon`).
                let renderer=ImageRenderer(content:MoonView(geometry:engine.moon(for:night).geometry).frame(width:60,height:60).clipShape(.circle).environment(\.nyx,neutral))
                renderer.scale=3
                guard let image=renderer.uiImage, let cgImage=image.cgImage, Self.drawn(cgImage), let png=image.pngData() else { continue }
                if (try? png.write(to:url,options:.atomic)) != nil { drawn=true }
            }
        }
        // Forget pictures of nights that have passed or places nothing shows any longer.
        if let folder=SharedSettings.moonImageURL(park:"x",night:.now)?.deletingLastPathComponent(),
           let files=try? FileManager.default.contentsOfDirectory(atPath:folder.path) {
            for file in files where file.hasPrefix("moon-") && !keep.contains(file) { try? FileManager.default.removeItem(at:folder.appendingPathComponent(file)) }
        }
        return drawn
    }
    /// The picture's centre is not transparent: the disc is drawn on an opaque square, so a draw
    /// that failed comes back clear there.
    nonisolated static func drawn(_ image:CGImage)->Bool {
        var pixel=[UInt8](repeating:0,count:4)
        return pixel.withUnsafeMutableBytes { buffer in
            guard let context=CGContext(data:buffer.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            // The image's centre pixel lands on the one-pixel canvas.
            context.draw(image,in:CGRect(x:-CGFloat(image.width/2),y:-CGFloat(image.height/2),width:CGFloat(image.width),height:CGFloat(image.height)))
            return buffer[3]>0
        }
    }
}

/// What the widget, the watch and reminders show of each followed place, reduced to when each part
/// was issued: the clouds, the models, the cloud layers, the smoke, the closure, the danger alert and
/// whether its access was checked, and when the aurora forecast the watch's What's up reads was
/// received, and which of them is tonight's answer, for which night (the watch leads with it, so a new
/// answer at a place already followed is handed over too). Two moments with the same value would hand
/// over the same thing; any new forecast or detail, a closure or danger posted or lifted, a park's
/// first check, a new answer for tonight, or a change in which places are followed makes it differ.
nonisolated struct FollowedData:Equatable,Sendable {
    nonisolated struct Stamp:Equatable,Sendable {
        var clouds:Date?
        var models:Date?
        var layers:Date?
        var air:Date?
        var closure:String?
        var danger:String?=nil
        var checked=false
    }
    let ids:[String]
    let stamps:[Stamp]
    var aurora:Date?=nil
    /// Tonight's answer (`PlanModel.tonightPick`) and the night it was picked for.
    var tonight:String?=nil
    var tonightNight:String?=nil
    init(ids:[String],forecasts:[String:Forecast],details:[String:ForecastDetail],closures:[String:String],aurora:Date?=nil,
         dangers:[String:String]=[:],checked:Set<String>=[],tonight:String?=nil,tonightNight:String?=nil) {
        self.ids=ids; self.aurora=aurora; self.tonight=tonight; self.tonightNight=tonightNight
        stamps=ids.map { id in
            let detail=details[id]
            return Stamp(clouds:forecasts[id]?.updated,models:detail?.models?.updated,layers:detail?.layers?.updated,air:detail?.air?.updated,closure:closures[id],
                         danger:dangers[id],checked:checked.contains(id))
        }
    }
}
/// What one park update can change that the widget's snapshot, the watch and reminders carry for any
/// park (not only the followed ones: a widget or the control can be set to any): each closure, each
/// danger alert where no closure stands, and which parks the update covered. A run republishes when it
/// differs before and after the update, so a new or lifted danger and a park's first check reach the
/// wrist and the widget in the same run, as a closure does.
nonisolated struct ParkUpdateMarks:Equatable,Sendable {
    let closures:[String:String]
    let dangers:[String:String]
    let checked:Set<String>
}

/// What a scene watches to keep the widgets, the watch and reminders in line (`SavedSkySync`): the
/// saved parks, the saved spots (the model first), the starting park the widgets and the watch fall
/// back to, the starting point the watch's At dusk follows, and the reminder switches. One list, for the
/// full app's window and Assistive Access alike.
private struct SavedUpkeep: ViewModifier {
    @Environment(PlanModel.self) private var model
    @AppStorage("notificationsEnabled") private var reminders=false
    @AppStorage("showerReminders") private var showerReminders=true
    let saved: [SavedPark]
    let spots: [SavedSpot]
    func body(content: Content) -> some View {
        content
            .onChange(of:model.homeID) { _,_ in update() }
            // Another starting town with the same nearest park: nothing followed changes, but Apple Watch's At dusk
            // turns by the starting point itself (`WatchContext.dusk`), so it is handed the new one at once.
            .onChange(of:NightVisionDusk.startingPoint(model)) { _,_ in if DebugScenario.screen == nil { model.savedSync.pushWatch(model) } }
            .onChange(of:reminders) { _,enabled in if enabled { update() } else { Task { await NotificationScheduler().remove() } } }
            .onChange(of:saved.map(\.parkID)) { _,_ in update() }
            .onChange(of:SavedSpotsFeed.signature(spots)) { _,_ in model.setSpots(spots); update() }
            .onChange(of:showerReminders) { _,_ in update() }
    }
    private func update() { Task { await model.savedSync.update(model,saved:saved,spots:spots) } }
}
extension View {
    /// `SavedUpkeep`, for a scene's saved parks and spots.
    func savedUpkeep(saved: [SavedPark], spots: [SavedSpot]) -> some View { modifier(SavedUpkeep(saved:saved,spots:spots)) }
}
/// Background time asked of iOS for one run, ended exactly once: by the run when it is done, or by
/// iOS's expiration handler when time is up (`expire`), which also cancels the run. Time handed back
/// before iOS's identifier arrives is handed back the moment it does.
@MainActor final class BackgroundTime {
    private let endTask:@MainActor (UIBackgroundTaskIdentifier)->Void
    private var identifier:UIBackgroundTaskIdentifier = .invalid
    private(set) var ended=false
    /// The run cancelled when time is up.
    var run:Task<Void,Never>?
    init(end:@escaping @MainActor (UIBackgroundTaskIdentifier)->Void) { endTask=end }
    func began(_ id:UIBackgroundTaskIdentifier) {
        guard id != .invalid else { return }
        if ended { endTask(id) } else { identifier=id }
    }
    func expire() { run?.cancel(); end() }
    func end() {
        guard !ended else { return }
        ended=true
        if identifier != .invalid { endTask(identifier); identifier = .invalid }
    }
}
