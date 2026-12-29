import SwiftUI
import SwiftData
import WidgetKit
import TipKit
import CoreSpotlight

struct RootView:View {
    @Environment(PlanModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    @Query private var saved:[SavedPark]
    /// The person's own spots, handed to the model before anything resolves a saved `pin:` id.
    @Query private var spots:[SavedSpot]
    @Environment(\.modelContext) private var context
    @AppStorage("onboardingComplete") private var onboarded=false
    @AppStorage(NightLook.nightVisionKey,store:SharedSettings.defaults) private var nightVision=false
    @AppStorage(NightTint.key,store:SharedSettings.defaults) private var brighterRed=false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// This window's tab and keyboard commands (each iPad window has its own).
    @State private var commands=SceneCommands()
    /// This window's tab, restored with the window (each iPad window keeps its own).
    @SceneStorage("tab") private var savedTab=0
    @State private var intro=false
    /// Cold launch: the launch screen's starfield paints first, then the app settles in.
    /// Never blocks input; skipped under Reduce Motion and in screenshot scenarios.
    @State private var revealed=DebugScenario.screen != nil
    /// The launch reveal has (logically) landed: Tonight's first count plays after it, not under it.
    @State private var launchSettled=DebugScenario.screen != nil
    /// The park a link, reminder or Spotlight opened, with its night: one value, so a later link
    /// presented above it never changes the night on this sheet.
    @State private var launch:LaunchPark?
    /// First light's park, while the sky reveals itself over the app.
    @State private var firstLight:Park?
    /// DEBUG promo capture (`-nyx-promo-hold 2`): Tonight's first count waits that many seconds after
    /// launch, so a recording sees it from zero on a settled screen. Always false in Release.
    @State private var promoHold=DebugScenario.number("-nyx-promo-hold") != nil
    /// The Tonight tab icon is today's real moon phase, drawn just after the first frame (the tab
    /// bar is still fading in) and again whenever Nyx returns.
    @State private var moonIcon=Self.icon(.tonight)
    /// The launch's own update of the saved parks has run: until then, becoming active (which
    /// also happens at launch) leaves it to that one rather than publishing twice.
    @State private var launchPublished=false
    /// The night-vision lamp's black cover (0 clear, 1 black), where it is heading, and its run.
    @State private var lampCover=0.0
    @State private var lampMotion=NightVisionLamp.Cover()
    @State private var lampTask:Task<Void,Never>?
    /// Where the lamp's dark grows from (the switch), while it grows; nil for an even fade.
    @State private var lampOrigin:CGPoint?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var typeSize
    /// This window's place among the windows a tapped reminder may open in (`NotificationRouter`).
    @State private var routerID=UUID()
    /// Requests waiting for this window to be brought forward (`forward`).
    @State private var forwarded:[()->Void]=[]
    /// The Tonight tab's stack: the parks its dial and rows opened. Emptied, it pops back to Tonight's first
    /// screen with the system's own transition, for a link that asks for Tonight itself (`showTonight`).
    @State private var tonightPath=NavigationPath()
    /// The navigation controller under Tonight's stack, for a page pushed by a link that is not in the
    /// path (`resetTonight`). Held weakly; never observed.
    @State private var tonightNavigation=NavigationHolder()
    /// Plan's, whose pages (the next six months, Ask Nyx) would hide the month a link turns to.
    @State private var planNavigation=NavigationHolder()
    /// The Journal's, whose pages would hide the question about a journal file opened from Files.
    @State private var journalNavigation=NavigationHolder()
    /// The tab bar recedes as a page scrolls down and returns on the way up, except where a bar that
    /// moves would cost someone their place: VoiceOver, Switch Control and accessibility text sizes.
    private var tabBarMinimize:TabBarMinimizeBehavior {
        voiceOver || switchControl || typeSize.isAccessibilitySize || DebugScenario.isEnabled("ax5") ? .never : .onScrollDown
    }

    private var palette:NyxPalette { NyxPalette.window(nightVision:nightVision,contrast:contrast,brighterRed:brighterRed,legibility:legibility) }
    var body:some View {
        Group {
            if model.loadError { CalmState(symbol:"moon",title:"The park library could not open",message:"Close and reopen Nyx. Your saved nights remain on this iPhone.").background(Color.black) }
            else if let screen=DebugScenario.screen,AppTab(route:screen) == nil {
                NavigationStack { DebugScreen(screen:screen,palette:palette) }
            } else {
                ZStack {
                // Removed once revealed, so its sky stops animating and sensing tilt behind the tabs.
                if !revealed { NightBackground().transition(.opacity) }
                // Four tabs: where (Tonight, Parks), when (Plan: the month, or the nights you are free),
                // and remember (Journal). Learn lives in Settings › About the sky and beside the sky it explains.
                // Each tab's content is tinted starlight (back buttons, menus, links, the close and done
                // buttons); only the selected tab below is amber, as the place you are.
                TabView(selection:$commands.tab) {
                    Tab(value:AppTab.tonight) {
                        NavigationStack(path:$tonightPath) {
                            TonightView()
                                .background(NavigationReader(holder:tonightNavigation).frame(width:0,height:0).accessibilityHidden(true))
                        }.modifier(TabChrome(tab:.tonight,tint:palette.ink))
                    } label:{ Label { Text(AppTab.tonight.title) } icon:{ moonIcon } }
                    // Parks becomes a list beside the park on a wide iPad; a stack in narrow windows and on iPhone.
                    Tab(value:AppTab.parks) { ParksTab().modifier(TabChrome(tab:.parks,tint:palette.ink)) } label:{ Self.label(.parks) }
                    Tab(value:AppTab.plan) { NavigationStack { PlanView().background(NavigationReader(holder:planNavigation).frame(width:0,height:0).accessibilityHidden(true)) }.modifier(TabChrome(tab:.plan,tint:palette.ink)) } label:{ Self.label(.plan) }
                        // A park held over Plan's tab item or sidebar row opens Plan, whose screen takes the drop (its month).
                        .springLoadingBehavior(.enabled)
                    Tab(value:AppTab.journal) { NavigationStack { JournalView().background(NavigationReader(holder:journalNavigation).frame(width:0,height:0).accessibilityHidden(true)) }.modifier(TabChrome(tab:.journal,tint:palette.ink)) } label:{ Self.label(.journal) }
                        // A night from Plan's month or a park held over the Journal's tab item or sidebar
                        // row opens the Journal, which takes the drop (`acceptsJournalDrop`). The tab item itself
                        // takes none: SwiftUI's tab drop destination did not fire on iPadOS 26 or 27.
                        .springLoadingBehavior(.enabled)
                }
                // A tab bar on iPhone; on iPad a tab bar that opens into a sidebar.
                .tabViewStyle(.sidebarAdaptable)
                .tabBarMinimizeBehavior(tabBarMinimize)
                // Content fades under the bars on every release: iOS 27's automatic edge is hard (a grey band
                // under the park page's picker, rows at full brightness under the tab bar), iOS 26's soft.
                .scrollEdgeEffectStyle(.soft,for:.all)
                // A followed night under way: a strip above the tabs that opens field mode (iOS 26.1).
                .modifier(NightInProgressAccessory { id in openField(id) })
                .tint(commands.sidebar ? palette.selectionTint : palette.accent)
                .tabViewSidebarHeader { Text(verbatim:"Nyx").font(.system(.title2,design:.serif)).foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader) }
                .opacity(revealed ? 1 : 0).scaleEffect(revealed ? 1 : 0.97)
                // Tonight's first answer waits for the person: not behind onboarding (from the first
                // frame, before the sheet rises) or first light, and not until the launch reveal has
                // landed, so the count never runs under the tabs' own fade-in. Swiping the sheet away releases it too.
                .environment(\.nyxRevealHeld,(!onboarded && DebugScenario.screen == nil) || intro || firstLight != nil || promoHold || !launchSettled)
                }
            }
        }
        // The first save offers reminders; the first journal entry may ask for a rating.
        .background(MomentsWatcher())
        .environment(commands).focusedSceneValue(commands)
        .background(WindowSceneReader(commands:commands).frame(width:0,height:0).accessibilityHidden(true))
        .environment(\.nyx,palette).environment(\.nyxReduceMotion,DebugScenario.isEnabled("reduce-motion")).environment(\.skyHome,model.home)
        .foregroundStyle(palette.ink,palette.muted,palette.muted).tint(palette.ink).preferredColorScheme(.dark)
        // The DEBUG field routes draw field mode inside the root, so the root hides the status bar for them as
        // presented field mode does (the root's own preference would otherwise win over the field view's).
        .statusBarHidden(palette.nightVision || ["field","field-compass"].contains(DebugScenario.screen ?? ""))
        .modifier(DebugTypeSize())
        .debugWindows()
        // Field mode draws its own red; filtering it twice would darken it below legible contrast.
        .modifier(NightVisionFilter(enabled:palette.nightVision && !["field","field-compass","assistive","assistive-tonight","assistive-saved"].contains(DebugScenario.screen ?? ""),red:palette.red))
        // The lamp turns the palette under its cover, at once; every other path (Control Center, Siri, a
        // Focus, onboarding) crossfades on the shared spring, and Reduce Motion on its short dissolve:
        // a colour change with nothing moving, never a cut of the whole screen.
        .animation(lampCover>0 ? nil : NyxMotion.spring(reduced:systemReduceMotion || DebugScenario.isEnabled("reduce-motion")),value:palette.nightVision)
        .overlay { LampCover(cover:lampCover,origin:lampOrigin).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
        .onChange(of:commands.lampRequest) { _,request in if let request { runLamp(request.on,announce:request.announce,origin:request.origin) } }
        // One soft tap at the turn, on every path (the lamp writes the setting under its cover), however
        // many switches are loaded: each visited tab's toolbar and onboarding have one.
        .sensoryFeedback(.impact(flexibility:.soft,intensity:0.7),trigger:nightVision)
        .sheet(isPresented:$intro,onDismiss:{ onboarded=true }) { OnboardingView { onboarded=true;intro=false }.nyxPresentation().environment(\.nyx,palette) }
        .sheet(item:$launch) { launch in ParkSheet(park:launch.park,initialDate:launch.night,whatsUp:launch.whatsUp,commands:commands) }
        .overlay { if let park=firstLight { FirstLightView(park:park,night:model.tonight(park),moment:DebugScenario.screen == nil ? .now : FirstLightDebug.moment(park:park,model:model)) { firstLight=nil }.environment(\.nyx,palette).modifier(DebugTypeSize()).modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red)) } }
        .onAppear { LaunchSignposts.firstFrame() }
        .onAppear { if DebugScenario.screen == nil, let tab=AppTab(rawValue:savedTab) { commands.tab=tab } }
        // A location found is a starting point chosen, from whichever screen asked (Tonight or Plan).
        .onChange(of:model.location.latitude != nil) { _,found in if found, DebugScenario.screen == nil { model.startChosen=true } }
        .onChange(of:commands.tab) { _,tab in savedTab=tab.rawValue }
        .task(id:commands.calendarRequest) { if let request=commands.calendarRequest, request.waits { await followOnceClear(request) } }
        // Field mode can open from Tonight or Control Center before any park page has appeared; its dawn
        // "Keep this night" needs the journal's store.
        .onAppear { KeepThisNight.container=context.container }
        .task {
            // First: links, reminders and the saved-place update below resolve spots through the model.
            model.setSpots(spots)
            moonIcon=RootView.currentMoonIcon()
            model.savedSync.palette=palette
            NotificationRouter.shared.connect(routerID) { route in openReminder(route) }
            MainWindows.activated(commands)
            if let screen=DebugScenario.screen { commands.tab=AppTab(route:screen) ?? .tonight }
            DebugScreens.launch(model:model,context:context,commands:commands)
            if let hold=DebugScenario.number("-nyx-promo-hold") { Task { try? await Task.sleep(for:.seconds(hold)); promoHold=false } }
            intro = !onboarded && DebugScenario.screen == nil
            if systemReduceMotion || DebugScenario.isEnabled("reduce-motion") { revealed=true; launchSettled=true }
            else {
                withAnimation(NyxMotion.launch,completionCriteria:.logicallyComplete) { revealed=true } completion:{ launchSettled=true }
                // The dial starts its count as the tabs finish arriving (about nine tenths there), so the
                // launch and the score read as one motion rather than two in a row.
                Task { try? await Task.sleep(for:.seconds(NyxMotion.launchSettle)); launchSettled=true }
            }
            // A file whose window closed while no other was open is asked about in the next one to open.
            openRequestedField(); openRequestedPark(); takeStrayJournals()
            // Every park's week, worked out off the main thread once the first frame is up, so Parks opens ready.
            Task(priority:.utility) { await model.prepareNights(model.parks,count:7) }
            if let link=DebugScenario.link { try? await Task.sleep(for:.seconds(1)); handle(DeepLink(link)) }
            await DebugScreens.follow(DebugScenario.linkSteps,commands:commands,close:closeTop) { arrive($0) }
            if DebugScenario.screen == nil { firstLight=await FirstLightWatcher.check(model:model) }
            if DebugScenario.screen == nil {
                LuminanceProof.shared.start()
                // After the world catalogue is read, so places abroad are found in it rather than read a second time.
                Task(priority:.utility) { await model.catalogReady(); try? await SpotlightIndexer.indexIfNeeded(model.parks) }
                await model.savedSync.update(model,saved:saved,spots:spots)
            }
            launchPublished=true
        }
        .onChange(of:scenePhase) { _,phase in
            // Ask iOS for the next background refresh whenever Nyx leaves the screen.
            if phase == .background, DebugScenario.screen == nil {
                SavedSkySync.scheduleRefresh()
                // Journals opened from other apps are copied into Documents/Inbox; ones left behind
                // by an import cut short are cleared, keeping one still waiting to be imported and
                // one being imported right now.
                model.releaseClosedJournals()
                let waiting=model.heldJournals
                Task.detached(priority:.utility) { JournalInbox.sweep(keeping:waiting) }
            }
            if phase == .active {
            // The window used last opens a tapped reminder, never one closed since.
            NotificationRouter.shared.connect(routerID) { route in openReminder(route) }
            MainWindows.activated(commands)
            moonIcon=RootView.currentMoonIcon()
            if firstLight == nil { Task { if let park=await FirstLightWatcher.check(model:model) { firstLight=park } } }
            // What waited for this window to come forward, then anything asked for meanwhile.
            let waiting=forwarded; forwarded=[]
            waiting.forEach { $0() }
            openRequestedField(); openRequestedPark(); takeStrayJournals()
        } }
        // "Tonight", the saved parks (and so reminders) and the night's Live Activity catch up whenever Nyx
        // comes forward, in whichever window: a park's own window in front of this one does the same. While
        // Nyx is on screen one window keeps "tonight" honest through sunrise, follows At dusk and carries
        // night vision's turn to Control Center, widgets, the watch and the Live Activity.
        .activeUpkeep(saved:saved,spots:spots,palette:palette,publish:launchPublished)
        .onDisappear { NotificationRouter.shared.disconnect(routerID) }
        .onReceive(NotificationCenter.default.publisher(for:FieldModeRequest.notification)) { _ in openRequestedField() }
        .onReceive(NotificationCenter.default.publisher(for:ParkOpenRequest.notification)) { _ in openRequestedPark() }
        // The saved parks and spots, the starting park and the reminder switches: the widgets' snapshot,
        // the watch and reminders follow each change, as in Assistive Access (`savedUpkeep`).
        .savedUpkeep(saved:saved,spots:spots)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            forward { withPlace(activity.userInfo?[CSSearchableItemActivityIdentifier] as? String) { open($0) } }
        }
        // A park and night handed off from park detail on another iPhone or iPad.
        .onContinueUserActivity(ParkHandoff.type) { activity in
            guard let handoff=ParkHandoff(userInfo:activity.userInfo) else { return }
            forward {
                withPlace(handoff.parkID) { park in
                    // A night that has passed since it was handed off opens tonight instead.
                    open(park,night:handoff.evening(in:park).flatMap { LaunchPark.night($0,tonight:model.tonight(park),whatsUp:false) })
                }
            }
        }
        .onOpenURL { arrive($0) }
        // A journal file whose window closed first: the window in front asks about it, now or once one is.
        .onChange(of:model.strayJournals) { if scenePhase == .active { takeStrayJournals() } }
        // Differentiate Without Color, Reduce Highlighting, Cross-Fade, reduced resources: read once, for every screen and sheet.
        .nyxAccessibility()
    }
    /// The toolbar switch's lamp: down to black over the rest of ~0.2 s, the palette turned under the
    /// cover with one soft tap and the state announced (unless VoiceOver was on the switch, which says
    /// its own value), then revealed on the shared spring. From a clear window the dark grows as a
    /// circle from the switch (`LampCover`), reaching every corner by the same moment the even fade
    /// would be black. A tap that lands mid-way starts again from wherever the cover is, toward the
    /// state now asked for, in the cover's present shape.
    private func runLamp(_ on:Bool,announce:Bool,origin:CGPoint?) {
        lampTask?.cancel()
        lampTask=Task { @MainActor in
            if on != nightVision {
                let now=Date.now, time=NightVisionLamp.dimTime(from:lampMotion.value(at:now))
                // The circle only from a clear window: a cover already partly down keeps its shape.
                if lampMotion.value(at:now)<=0.001 { lampOrigin=origin }
                lampMotion=NightVisionLamp.Cover(from:lampMotion.value(at:now),to:1,start:now,duration:time)
                withAnimation(.easeIn(duration:time)) { lampCover=1 }
                try? await Task.sleep(for:.seconds(time))
                guard !Task.isCancelled else { return }
                var quiet=Transaction(); quiet.disablesAnimations=true
                // Wholly black either way now; the reveal is the even fade.
                withTransaction(quiet) { nightVision=on; lampOrigin=nil }
                if announce { NightVisionLamp.announce(on) }
            }
            let start=Date.now
            lampMotion=NightVisionLamp.Cover(from:lampMotion.value(at:start),to:0,start:start,duration:NightVisionLamp.reveal)
            withAnimation(NyxMotion.spring) { lampCover=0 }
            try? await Task.sleep(for:.seconds(NightVisionLamp.reveal))
            guard !Task.isCancelled else { return }
            commands.lampTarget=nil; lampOrigin=nil
        }
    }
    /// What a link, a reminder, Siri or Control Center asks of this window is shown in it. When the window
    /// is out of sight (a park's own window full screen in front of it on iPad), it is brought forward
    /// first and the request waits for it, so nothing opens unseen.
    private func forward(_ act:@escaping ()->Void) {
        guard let scene=commands.windowScene, scene.activationState == .background else { act(); return }
        forwarded.append(act)
        UIApplication.shared.activateSceneSession(for:UISceneSessionActivationRequest(session:scene.session)) { _ in
            // Not brought forward: shown where it would have been, rather than lost.
            Task { @MainActor in let waiting=forwarded; forwarded=[]; waiting.forEach { $0() } }
        }
    }
    /// An address the system handed Nyx: a journal export opened from Files, which the Journal tab offers to
    /// import, or a link.
    private func arrive(_ url:URL) {
        if url.isFileURL, url.pathExtension.lowercased() == JournalArchive.fileExtension { openJournal(url) } else { handle(DeepLink(url)) }
    }
    /// Widgets, Spotlight, Live Activities, calendar events Nyx drafted and In-App Events all land here.
    private func handle(_ link:DeepLink?) {
        forward { route(link) }
    }
    private func route(_ link:DeepLink?) {
        switch link {
        case .park(let id): withPlace(id) { open($0) }
        case .parkNight(let id,let day): withPlace(id) { open($0,night:LaunchPark.night(day.evening(in:$0),tonight:model.tonight($0),whatsUp:false)) }
        case .tonight: commands.links.add { await commands.links.settled(); showTonight() }
        case .field(let id): openField(id)
        case .whatsUp(let id,let day): withPlace(id) { open($0,night:LaunchPark.night(day.evening(in:$0),tonight:model.tonight($0),whatsUp:true)) }
        case .calendar(let id,let year,let month):
            withPlace(id) { _ in
                commands.tab = .plan
                let closed=closeParkPages()
                // Plan's stack goes back to its month, as Tonight's does, only with nothing (a journal draft) left above it.
                if closed.remaining == 0, let navigation=planNavigation.controller, navigation.viewControllers.count>1 { navigation.popToRootViewController(animated:true) }
                commands.calendarRequest=CalendarRequest(parkID:id,year:year,month:month,closesNight:closed.close == .night,waits:closed.remaining>0)
            }
        case nil: break
        }
    }
    /// A month held for something that must not be lost (`CalendarRequest.waits`) is followed once the last page
    /// over this window has closed and Plan is back on its first screen: one place for every sheet, alert or
    /// explainer that can stand over Plan, whichever it was and whatever it opened in its turn (the starting
    /// point picker opens the location explainer). Looks only while a month is held.
    private func followOnceClear(_ held:CalendarRequest) async {
        while true {
            await commands.links.settled()
            // Given up: the window has gone, the month was followed, or another link asked for another one.
            guard !Task.isCancelled, commands.calendarRequest == held else { return }
            let plan=planNavigation.controller
            if HeldMonth.clear(covered:commands.covered,planPages:plan?.viewControllers.count ?? 1,planMoving:plan?.transitionCoordinator != nil) {
                commands.followHeldCalendarRequest()
                return
            }
            try? await Task.sleep(for:.milliseconds(250))
        }
    }
    /// A journal file opened from Files: the Journal asks whether to import it, seen once the park pages and
    /// Settings over the window have closed. A draft stays, and the file waits for it to close: the question
    /// belongs to the Journal under it, which could not ask.
    private func openJournal(_ file:URL) {
        // Known at once, so a sweep of the inbox never clears it while it waits (`JournalInbox`).
        if !model.waitingJournals.contains(file) { model.waitingJournals.append(file) }
        forward {
            commands.links.add {
                await commands.links.settled()
                makeWayForJournal()
                await commands.links.settled()
                // Waiting here would hold up every later link, so the file waits beside the queue.
                Task {
                    // In a window out of sight (iPad) the question would be asked of no one.
                    await model.offerJournal(file,in:JournalWindow(id:ObjectIdentifier(commands),gone:{ commands.windowGone },
                                                                  clear:{ commands.windowScene?.activationState != .background && commands.topController?.presentingViewController == nil },
                                                                  settled:{ await commands.links.settled() },
                                                                  // Only for a page: a tip's popover goes by itself, and choosing the tab at every look would hold the window there.
                                                                  makeWay:{ if !parkPages().layers.isEmpty { makeWayForJournal() } },show:{
                        commands.tab = .journal
                        // The Journal's first screen asks, so a night opened over it gives way.
                        if let journal=journalNavigation.controller, journal.viewControllers.count>1 { journal.popToRootViewController(animated:true) }
                    }))
                }
            }
        }
    }
    /// Turns the window to the Journal and closes the park pages, Settings or night sheet that would hide its question.
    /// With anything else over them (a draft, the calendar's editor, an alert) all stay as they are: asked again once
    /// that has closed (`offerJournal`). Settings is closed before its tab has gone, which forgets that it is open.
    private func makeWayForJournal() {
        let layers=parkPages().layers
        guard LinkedPages.remaining(layers,after:LinkedPages.close(layers)) == 0 else { return }
        commands.tab = .journal
        if closeParkPages().close == .night { commands.closeNightSheet() }
    }
    private func takeStrayJournals() {
        guard !model.strayJournals.isEmpty, !commands.windowGone else { return }
        let files=model.strayJournals
        model.strayJournals=[]
        files.forEach(openJournal)
    }
    /// Tonight itself (`nyx://tonight`: a widget, an essay's "Tonight's darkest place", the Tonight control):
    /// its first screen, whatever was pushed over it or opened over the window as a park page. Asked from a
    /// page already on the Tonight tab, choosing the tab alone would change nothing. Anything else presented
    /// (a journal draft, ⌘N's editor) stays, and so does the page it was opened from: Tonight's stack goes
    /// back only when nothing is left above it. Tonight hears the request every time (`SceneCommands.askTonight`)
    /// and returns its dial to tonight and its page to the top; Plan closes its night sheet.
    private func showTonight() {
        commands.tab = .tonight
        let closed=closeParkPages()
        commands.askTonight(closesNight:closed.close == .night)
        if closed.remaining == 0 { resetTonight() }
    }
    /// Tonight's stack back to its first screen, by the system's pop: the path emptied (the parks its dial
    /// and rows opened, and every page pushed above them), or, for a page a capsule pushed with no value in
    /// the path, the navigation controller's own pop to its root, which SwiftUI follows as it does a back swipe.
    /// What is pushed is read from that controller, as Plan's is, whichever tab was on screen when it was.
    private func resetTonight() {
        if !tonightPath.isEmpty { tonightPath=NavigationPath() }
        else if let navigation=tonightNavigation.controller, navigation.viewControllers.count>1 { navigation.popToRootViewController(animated:true) }
    }
    /// Closes the park pages a link opened over this window, from the top down to the first presentation
    /// that is not one; that one and what lies under it stay (`LinkedPages.close`). Returns what closes, and
    /// how many presentations stay above the tabs. For a link to Tonight or to Plan's calendar, which would
    /// otherwise change unseen under a park's page. Asked only of a window at rest (`LinkQueue.settled`).
    @discardableResult private func closeParkPages()->(close:LinkedPages.Close,remaining:Int) {
        let (stack,layers)=parkPages()
        let close=LinkedPages.close(layers)
        switch close {
        // Plan closes its own sheet when it hears the request (`showTonight`).
        case .none, .night: break
        // The first park opened over the tabs is SwiftUI's own sheet (`launch`): closing it closes what is above it too.
        case .launch: launch=nil
        // The tab's own sheet, closed as an essay's link closes it.
        case .settings: commands.closeSettingsSheet()
        case .from(let index): stack[index].presentingViewController?.dismiss(animated:true)
        }
        return (close,LinkedPages.remaining(layers,after:close))
    }
    /// What stands over this window's tabs, bottom first, and what each is.
    private func parkPages()->(stack:[UIViewController],layers:[LinkedPages.Layer]) {
        guard let top=commands.topController else { return ([],[]) }
        // This window's presentations, bottom first: not one already closing (Settings, as a link from Learn
        // leaves it), nor a tip's popover, which goes with the page it points at.
        var stack:[UIViewController]=[]
        var page=top
        while let under=page.presentingViewController {
            if !page.isBeingDismissed, page.modalPresentationStyle != .popover { stack.insert(page,at:0) }
            page=under
        }
        let layers=stack.enumerated().map { index,page in
            if page is ParkSheetHost { return LinkedPages.Layer.park }
            guard index == 0 else { return .other }
            return launch != nil ? .launch : commands.nightSheet ? .night : commands.settingsOpen ? .settings : .other
        }
        return (stack,layers)
    }
    /// Opens a park from a reminder, Spotlight, a widget or a link (at a given night, and at What's
    /// up, when the link names one). When another sheet is already up (a journal draft, a
    /// breakdown), the park is presented above it instead of waiting or dismissing it, so nothing
    /// the person was doing is lost. Asked only of a window at rest (`LinkQueue.settled`): UIKit drops what is
    /// presented on a page that is opening or closing.
    private func open(_ park:Park,night:(date:Date,whatsUp:Bool)?=nil) {
        let page=LaunchPark(park:park,night:night?.date,whatsUp:night?.whatsUp ?? false)
        // This window's own stack: a link or reminder never opens over another iPad window.
        guard let top=commands.topController, top.presentingViewController != nil else {
            // Nothing is over the tabs, so a page still named here has closed: a new identity opens it again.
            launch=launch.map(page.replacing) ?? page
            return
        }
        // The same page already on top (a widget or reminder tapped twice, or a link from inside it): a fresh
        // one replaces it, at the night and place the link names, never stacked twice and never ignored, since
        // the page may have moved to another night or pushed an essay since it opened.
        if LaunchPark.replaces(page,onTop:onTop(top)) {
            if let launch, !(top is ParkSheetHost) { self.launch=page.replacing(launch); return }
            let under=top.presentingViewController
            top.dismiss(animated:true) { under?.present(parkHost(page),animated:true) }
            return
        }
        top.present(parkHost(page),animated:true)
    }
    private func parkHost(_ page:LaunchPark)->ParkSheetHost {
        let detail=ParkSheet(park:page.park,initialDate:page.night,whatsUp:page.whatsUp,commands:commands).environment(model).modelContainer(context.container)
        return ParkSheetHost(page:page.key,rootView:AnyView(detail))
    }
    /// The page on top of this window's presentations, when it is a park a link opened: one presented
    /// here (`ParkSheetHost`), or the first, SwiftUI's own sheet over the tabs while nothing is above it.
    private func onTop(_ top:UIViewController)->String? {
        if let host=top as? ParkSheetHost { return host.page }
        guard let launch, top.presentingViewController?.presentingViewController == nil else { return nil }
        return launch.key
    }
    /// Opens field mode when Control Center, Siri or Shortcuts asked for it: the named place and no
    /// other (a place abroad on a cold launch once the catalogue is read); with none named, the last
    /// place used in the field, else the starting place.
    private func openRequestedField() {
        guard DebugScenario.screen == nil, let request=FieldModeRequest.take() else { return }
        forward {
            if let id=request.parkID { openField(id); return }
            let last=SharedSettings.defaults.string(forKey:FieldModeRequest.lastParkKey)
            commands.links.add {
                // "Tonight" as of now first, as `withPlace` does for a named place.
                model.tick()
                if let park=await model.usualFieldPlace(lastUsed:last) { await FieldPresenter.show(park:park,model:model,in:commands) }
            }
        }
    }
    /// A tapped reminder opens the night it announced (a shower reminder at What's up).
    private func openReminder(_ route:ReminderRoute) {
        forward { withPlace(route.parkID) { park in open(park,night:route.day.flatMap { LaunchPark.night($0.evening(in:park),tonight:model.tonight(park),whatsUp:route.whatsUp) }) } }
    }
    /// Opens the park Spotlight, Siri or a snippet's "Open in Nyx" asked for (`OpenParkIntent`),
    /// or the Tonight tab when the Tonight control was tapped before any park was saved.
    private func openRequestedPark() {
        guard DebugScenario.screen == nil, let request=ParkOpenRequest.take() else { return }
        forward {
            guard let id=request.parkID else { route(.tonight); return }
            // A night the best-night card named opens as a widget's link to that night does.
            if let day=request.night.flatMap(TripDay.init(iso:)) { route(.parkNight(park:id,day:day)) } else { withPlace(id) { open($0) } }
        }
    }
    /// Every route from outside (links, widgets, reminders, Spotlight, Handoff, Siri) finds its place
    /// here: at once when it is known; a place abroad named on a cold launch, before the world catalogue
    /// is read, once it is (`PlanModel.place(named:)`). An id Nyx does not know opens nothing, never another place.
    /// Each acts in the order it came, on a window where nothing is opening or closing any more (`LinkQueue`).
    private func withPlace(_ id:String?,_ act:@escaping (Park)->Void) {
        guard let id else { return }
        commands.links.add {
            guard let park=await place(id) else { return }
            await commands.links.settled()
            act(park)
        }
    }
    /// Field mode at a named place, which waits for the window itself (`FieldPresenter.show`).
    private func openField(_ id:String) {
        commands.links.add { if let park=await place(id) { await FieldPresenter.show(park:park,model:model,in:commands) } }
    }
    private func place(_ id:String) async->Park? {
        // "Tonight" as of now first: a request handled as Nyx comes forward, right after a night turned
        // over, may arrive before the window's upkeep has looked at the clock (`ActiveUpkeep`).
        model.tick()
        return await model.place(named:id)
    }
    /// DEBUG `-nyx-links`: what is on top, closed as its own Close button closes it.
    private func closeTop() {
        #if DEBUG
        let top=commands.topController
        if let field=top as? FieldHostingController { field.close() }
        else if top is ParkSheetHost { top?.dismiss(animated:true) }
        else if launch != nil { launch=nil }
        else { commands.closeSettingsSheet() }
        #endif
    }
    /// A tab's symbol in one colour, so the selected tab's takes the bar's amber with its title. Left to itself it
    /// is drawn in the window's three styles (`foregroundStyle(_:_:_:)` below), which the bar's tint never reaches.
    private static func icon(_ tab:AppTab)->Image { Image(systemName:tab.symbol).symbolRenderingMode(.monochrome) }
    private static func label(_ tab:AppTab)->some View { Label { Text(tab.title) } icon:{ icon(tab) } }
    private static func currentMoonIcon()->Image {
        let moon=AstronomyEngine().moonPhase(at:.now)
        let renderer=ImageRenderer(content:MoonDisc(illumination:moon.illumination,waxing:moon.waxing,iconMode:true).frame(width:24,height:24))
        renderer.scale=3
        return renderer.uiImage.map{Image(uiImage:$0).renderingMode(.template)} ?? Image(systemName:"moon").symbolRenderingMode(.monochrome)
    }
}
/// What a link, reminder or Spotlight asked the main window to open: the park, the night, and
/// whether to scroll to What's up. Which page it is (`key`) is all three, so a different night is a new
/// sheet; its identity adds how many times that page was opened afresh in its place (`replacing`).
struct LaunchPark: Identifiable, Equatable {
    let park:Park
    var night:Date?=nil
    var whatsUp=false
    /// Opened afresh over the same page this many times: a new identity, so SwiftUI's sheet presents it again.
    var opening=0
    var key:String { "\(park.id)|\(night?.timeIntervalSince1970 ?? 0)|\(whatsUp)" }
    var id:String { opening == 0 ? key : "\(key)#\(opening)" }
    /// This page again, to replace `shown` (the same page, already on screen) with a fresh one.
    func replacing(_ shown:LaunchPark)->LaunchPark { var fresh=self; fresh.opening=shown.opening+1; return fresh }
    /// The night a link, reminder or Handoff names, while it is still ahead: one already past opens
    /// tonight instead (at What's up, when that was asked for), as a restored park window does.
    nonisolated static func night(_ evening:Date,tonight:Date,whatsUp:Bool)->(date:Date,whatsUp:Bool)? {
        if evening>=tonight { return (evening,whatsUp) }
        return whatsUp ? (tonight,true) : nil
    }
    /// Whether a page asked for replaces the one on top (`onTop`, its `key`) rather than opening above it:
    /// the same park, night and What's up, so a second tap of a widget or reminder never stacks the same
    /// page twice (a fresh one takes its place, back at the night asked for), while another park or
    /// another night still opens above it.
    static func replaces(_ page:LaunchPark,onTop:String?)->Bool { page.key == onTop }
}
/// The park pages a link opened over a window, and what `nyx://tonight` closes of them: from the top down,
/// every park page, to the first presentation that is not one (a journal draft), which stays with all under
/// it. Settings, with nothing but park pages above it, closes too. The first park page over the tabs is SwiftUI's own sheet (`launch`), and Plan's night sheet (`night`)
/// may hold the page the link was followed from; closing either closes everything above it, so each closes
/// only when nothing but park pages stands above it.
nonisolated enum LinkedPages {
    nonisolated enum Layer: Equatable { case park, launch, night, settings, other }
    nonisolated enum Close: Equatable {
        case none
        /// SwiftUI's sheet over the tabs, with everything above it.
        case launch
        /// Plan's night sheet, with everything above it.
        case night
        /// The tab's Settings, with everything above it.
        case settings
        /// The presentation at this index (bottom first) and everything above it.
        case from(Int)
    }
    /// What to close of `layers`, this window's presentations bottom first.
    static func close(_ layers:[Layer])->Close {
        var index=layers.count-1
        while index>=0, layers[index] == .park { index-=1 }
        if index<0 { return layers.isEmpty ? .none : .from(0) }
        if index == 0, layers[0] == .launch { return .launch }
        if index == 0, layers[0] == .night { return .night }
        if index == 0, layers[0] == .settings { return .settings }
        return index == layers.count-1 ? .none : .from(index+1)
    }
    /// How many presentations stay above the tabs after `close`.
    static func remaining(_ layers:[Layer],after close:Close)->Int {
        switch close {
        case .none: layers.count
        case .launch, .night, .settings: 0
        case .from(let index): index
        }
    }
}
/// When a month that waited may be shown: nothing left over the window, and Plan on its first screen at rest. A
/// page pushed there goes with the mode it was opened from, so Plan turns only once it is left.
nonisolated enum HeldMonth {
    static func clear(covered:Bool,planPages:Int,planMoving:Bool)->Bool { !covered && planPages<=1 && !planMoving }
}
/// The navigation controller under a SwiftUI stack, held weakly (`NavigationReader`).
@MainActor final class NavigationHolder {
    weak var controller:UINavigationController?
}
/// A view controller with no view of its own inside a stack's first screen, which hands its holder the
/// navigation controller the stack is drawn in.
private struct NavigationReader:UIViewControllerRepresentable {
    let holder:NavigationHolder
    func makeUIViewController(context:Context)->Probe { Probe(holder:holder) }
    func updateUIViewController(_ probe:Probe,context:Context) { probe.holder=holder; probe.report() }
    final class Probe:UIViewController {
        var holder:NavigationHolder
        init(holder:NavigationHolder) { self.holder=holder; super.init(nibName:nil,bundle:nil) }
        @available(*,unavailable) required init?(coder:NSCoder) { return nil }
        override func didMove(toParent parent:UIViewController?) { super.didMove(toParent:parent); report() }
        override func viewWillAppear(_ animated:Bool) { super.viewWillAppear(animated); report() }
        func report() { if let navigationController { holder.controller=navigationController } }
    }
}
/// A park page presented by `RootView.open` above another sheet, carrying which page it is, so the same
/// link tapped again finds it on top.
private final class ParkSheetHost:UIHostingController<AnyView> {
    let page:String
    init(page:String,rootView:AnyView) { self.page=page; super.init(rootView:rootView) }
    @available(*,unavailable) required init?(coder:NSCoder) { return nil }
}
/// A park opened from a reminder, Spotlight or a widget. It reads night vision and Increase
/// Contrast itself, so it matches the app (and follows a Control Center switch) wherever it is
/// presented, including above another sheet. It carries the window's commands as a layer of its
/// own (`SceneCommands.layer`), so ⌘R, ⌘← ⌘→ and ⌘⇧N reach the page on top and never the one under it.
private struct ParkSheet:View {
    let park:Park
    var initialDate:Date?=nil
    var whatsUp=false
    let commands:SceneCommands
    @State private var layer=SceneCommands.newLayer()
    @Environment(PlanModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    @AppStorage(NightLook.nightVisionKey,store:SharedSettings.defaults) private var nightVision=false
    @AppStorage(NightTint.key,store:SharedSettings.defaults) private var brighterRed=false
    var body:some View {
        NavigationStack {
            ParkDetailView(park:park,initialDate:initialDate,focusWhatsUp:whatsUp).toolbar { ToolbarItem(placement:.cancellationAction) { Button(role:.close) { dismiss() } } }.environment(\.parkInSheet,true)
        }
        .environment(\.nyxTab,layer).environment(commands).environment(\.skyHome,model.home)
        .onAppear { commands.layer(layer,shown:true) }
        .onDisappear { commands.layer(layer,shown:false) }
        // The palette goes outside the presentation's style, which reads it to redden the whole sheet.
        .nyxPresentation().nyxAccessibility().environment(\.nyx,NyxPalette.window(nightVision:nightVision,contrast:contrast,brighterRed:brighterRed,legibility:legibility))
    }
}
extension NyxPalette {
    /// A window's palette from the person's settings (a main window, a park's own window, a park opened over
    /// one); DEBUG captures add their scenario's night vision, contrast, brighter red and bold text.
    static func window(nightVision:Bool,contrast:ColorSchemeContrast,brighterRed:Bool,legibility:LegibilityWeight?)->NyxPalette {
        NyxPalette(nightVision:nightVision || DebugScenario.state=="night-vision" || DebugScenario.isEnabled("night-vision"),highContrast:contrast == .increased || DebugScenario.isEnabled("contrast"),brighterRed:brighterRed || DebugScenario.isEnabled("brighter-red"),boldText:legibility == .bold || DebugScenario.isEnabled("bold"))
    }
}
#Preview("Tab shell") { RootView().environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self,SavedSpot.self],inMemory:true) }
