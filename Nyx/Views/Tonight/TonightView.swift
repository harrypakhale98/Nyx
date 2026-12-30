import SwiftUI
import TipKit

struct TonightView: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @MotionReduced private var reduceMotion: Bool
    @Environment(\.nyxAccess) private var access
    @State private var shooting=0.0
    /// The pull's gathered star; only the meteor's overlay reads it.
    @State private var pull=PullGather()
    @State private var refreshed=0
    /// "I'm going" turned off on Your night, felt here since that panel leaves with its night.
    @State private var goingStops=0
    /// The subtle double tap: Tonight's answer is a night a reminder would announce.
    @State private var found=0
    /// The park, night and score the hero dial last settled on (`ScoreReveals.key`): the double tap
    /// waits until it is the hero's own, so a new park or ranking waits for its dial too.
    @State private var heroSettledKey:String?
    @Environment(\.openURL) private var openURL
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @Environment(\.scenePhase) private var scenePhase
    private var location:LocationService { model.location }
    @State private var explainLocation=false
    @State private var chooseHome=false
    /// The answer's "Darkest within 200 mi" was tapped: the page moves to where that reach is set.
    @State private var toStart=0
    /// A save from a park row's menu could not be stored.
    @State private var saveFailed=false
    @Namespace private var zoom
    /// The zoom space of the hero's hidden, measured twin of the pill, so it is never a transition's source.
    @Namespace private var twinZoom
    private func nearMe() { StartingPointSheets.nearMe(model) { explainLocation=true } }
    private var candidates:[Park] { reach().places }
    /// Everything in reach (`PlanModel.placesInReach`), as Plan's best nights and the trip planner see it.
    private func reach(radiusMeters:Double?=nil)->(places:[Park],world:Bool) { model.placesInReach(radiusMeters:radiusMeters) }
    private var from:(latitude:Double,longitude:Double)? { model.reachOrigin }
    /// Ranked once per update of the page (the body reads it into `best` and passes it down). Abroad a
    /// radius can hold hundreds of places: until their nights are worked out off the main thread
    /// (`PlanModel.prepareReach`), the page shows no answer from a shortlist (`TonightReach.pool`): a place
    /// beyond it could lead once all are ranked. It keeps the last answer from a whole set (`kept`)
    /// meanwhile, or shows the loader when there is none; the shortlist is only the loader's order of work.
    private func best(_ all:[Park])->[Park] { Array(ranked(all).prefix(5)) }
    /// The places ranked, darkest first. While tonight at every place is worked out, the kept answer in the
    /// order it was ranked: never hundreds of nights worked out on the main thread (after a night turns over).
    private func ranked(_ all:[Park])->[Park] {
        guard TonightReach.waits(all,prepared:model.preparedReach) else { return model.ranked(all) }
        return TonightReach.pool(all,prepared:model.preparedReach,kept:kept?.places,leader:kept?.leader) ?? model.ranked(model.shortlist(all))
    }
    /// The last places in reach that were ranked whole, darkest first, and the place they named: kept on
    /// screen while a wider or narrower radius, a moved location or the next night is being worked out (`TonightReach.pool`).
    @State private var kept:(places:[Park],leader:String?)?
    /// The same for the places a wider radius would add (`farther(than:shortlist:)`).
    @State private var widerPrepared:String?
    /// The places' 30 nights behind "Darker on…" (`NightPlanner.horizon`), worked out off the main thread first.
    @State private var aheadPrepared:String?
    /// "Darker on…" for the inputs it was worked out from (`DarkerMemo`).
    @State private var darkerMemo=DarkerMemo()
    /// The nearest dark sky when the places in reach are bright or absent (`DarkerSky`), for the
    /// key it was worked out for; worked out off the main thread from the bundled light map.
    @State private var darkerSky:(key:String,offer:DarkerSky.Offer?)?
    @State private var width=0.0
    /// The page's height between its bars, and the dial's top in the page: an iPhone in landscape sizes the dial to them.
    @State private var pageHeight=0.0
    @State private var dialTop=0.0
    /// What stands above the dial in one column, and a closure under it, measured: an iPhone in
    /// landscape sets the pill beside the dial when they leave it too little room (`pillBeside`).
    @State private var heroFit=HeroFit()
    /// The column beside the dial, measured there: how the steps and the way back stand (`stepsBeside`).
    @State private var besideFit=BesideFit()
    /// The dial's band word's size (the title 3 style's 20 pt, scaled), for the smallest landscape dial
    /// that keeps it inside (`CelestialGauge.compactLabelsFrom`).
    @ScaledMetric(relativeTo:.title3) private var bandSize=20.0
    /// The mark beside the line about an event ahead.
    @ScaledMetric(relativeTo:.subheadline) private var glyphSize=15.0
    /// Wide iPad: the night chosen on the best park's river, with that park, and whether it is being
    /// dragged. Kept with its park, so a new best park (another radius or starting point) starts at
    /// its own tonight rather than carrying the old park's date.
    @State private var riverNight:RiverChoice?
    @State private var scrubbing=false
    /// The night the dial shows, in nights after tonight (`TonightScrub`, 0…13): stepped by a horizontal
    /// drag across the dial, VoiceOver's adjustable action, ⌘← ⌘→ where no river is beside it, or the
    /// step buttons. Each night re-ranks the places in reach, so the dial answers "where" for any night.
    @State private var dialNight=TonightView.debugNight
    /// The night the page's sky follows: the dial's once the finger lifts, so the sky and its Moon change
    /// once on release rather than on every detent, as the river holds the park page's sky.
    @State private var skyNight=TonightView.debugNight
    /// The dial's night as the current drag began; nil between drags.
    @State private var dragFrom:Int?
    /// True while a finger scrubs the dial (`DialPan` begins only on a sideways drag, so the page still
    /// scrolls); nil once it lifts or the system cancels the drag.
    @State private var dialDrag:Bool?=nil
    /// Bumped once per night the dial steps to: the light tick of a scrub detent.
    @State private var dialDetents=0
    @State private var dialTipDone=false
    /// Where the page is scrolled: back to the top when a link asks for Tonight itself (`SceneCommands.tonightRequest`).
    @State private var pageScroll=ScrollPosition()
    @Environment(\.layoutDirection) private var layoutDirection
    private let dialTip=DialNightsTip()
    /// `-nyx-tonight-night 6` (DEBUG captures): the dial opens on that night.
    private static var debugNight:Int {
        #if DEBUG
        return TonightScrub.clamp(Int(DebugScenario.number("-nyx-tonight-night") ?? 0))
        #else
        return 0
        #endif
    }
    /// A wide iPad: the answer on the left, the ways to change the question on the right.
    private var wide:Bool { WideLayout.columns(width:width,largeText:typeSize.isAccessibilitySize)==2 }
    /// The world catalogue abroad or near a border (`PlanModel.awaitingWorld`), the offline caches
    /// still being read after the first frame (`PlanModel.cachesPending`), or abroad, tonight at the
    /// hundreds of places in reach still being worked out with no earlier answer to keep (`TonightReach.pool`):
    /// the loader, never a score those reads are about to change, nor the national parks' empty state.
    private func isLoading(_ all:[Park])->Bool {
        DebugScenario.state=="loading" || model.awaitingWorld || model.cachesPending || TonightReach.pool(all,prepared:model.preparedReach,kept:kept?.places,leader:kept?.leader) == nil
    }
    var body: some View {
        let all=candidates
        let loading=isLoading(all)
        // Every place in reach, once all can be ranked (`TonightReach.pool`); nil while an earlier answer is kept.
        let whole=TonightReach.waits(all,prepared:model.preparedReach) ? nil : all
        let order=ranked(all), best=Array(order.prefix(5))
        let widerList=widerShortlist(than:best.first,inReach:all)
        let empty=best.isEmpty || DebugScenario.state=="empty"
        let worthy=worthyNight(best.first,empty:empty,loading:loading)
        let heroReady=best.first.map { heroSettledKey==revealKey(model.night($0)) } ?? false
        // Another night on the dial waits for the places' coming nights, worked out off the main thread for
        // "Darker on…" (`aheadPrepared`): a step then only reads nights the model already keeps.
        let aheadParks=aheadPool
        let ready = !best.isEmpty && !loading && aheadPrepared==TonightReach.key(aheadParks)
        let offset=ready ? dialNight : 0, skyOffset=ready ? skyNight : 0
        let shown=answer(offset:offset,best:best,ahead:aheadParks)
        let sky=skyOffset==offset ? shown.first : answer(offset:skyOffset,best:best,ahead:aheadParks).first
        ScrollViewReader { proxy in
        ScrollView {
            if wide, !loading, !empty, let park=best.first, let night=shown.first {
                OnFold { folded in
                VStack(alignment:.leading,spacing:22) {
                    if !model.startChosen { firstRun }
                    // The two columns meet at iPhone Duo's fold on its inner display, half open or flat.
                    FoldColumns(narrow:.trailing,narrowMax:500,spacing:NyxMetrics.columnGap) {
                        // On a fold the week's grid stays in the first column, so no night sits on the crease.
                        VStack(spacing:26) { GoingPanel(hero:night,stopped:letGo); hero(night,others:Array(shown.dropFirst()),offset:offset,ready:ready).ownType(); if offset==0 { farther(than:park,shortlist:widerList).ownType() }; darkArea(all).ownType(); ahead(night.park,held:offset>0 ? night.id : nil).ownType(); if folded { weekAcross.ownType() } }.frame(maxWidth:.infinity)
                        VStack(alignment:.leading,spacing:22) { StartingPointPanel(rule:false,askedAbove:!model.startChosen,choose:{ chooseHome=true },nearMe:nearMe).id(Self.startID); more(shown,offset:offset).ownType(); fromHome(hero:park,darker:shownDarker(night,offset:offset)).ownType(); LookingBackPanel(); extras(hero:park).ownType() }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    // Where, then when: the week at every park in reach fills the window's lower half.
                    if !folded { weekAcross.ownType() }
                }.padding(NyxMetrics.pagePadding).readableColumn(WideLayout.twoColumnMaximum)
                }.ownType()
            } else {
                VStack(alignment:.leading,spacing:22) {
                    if !model.startChosen { firstRun }
                    // A night the person said they are going to leads: their own plan before tonight's answer.
                    // At accessibility sizes it follows the answer, so the score stays on the first screen.
                    if !loading, !typeSize.isAccessibilitySize { GoingPanel(hero:shown.first,stopped:letGo) }
                    if loading { ConstellationLoader().frame(maxWidth:.infinity) }
                    else if empty { CalmState(symbol:"moon.stars",title:"A little farther from here",message:emptyMessage);farther(than:nil,shortlist:widerList).ownType();darkArea(all).ownType();StartingPointPanel(askedAbove:!model.startChosen,choose:{ chooseHome=true },nearMe:nearMe).id(Self.startID);fromHome(hero:nil).ownType() }
                    else if let park=best.first, let night=shown.first {
                        hero(night,others:Array(shown.dropFirst()),offset:offset,ready:ready).ownType()
                        if typeSize.isAccessibilitySize { GoingPanel(hero:night,stopped:letGo) }
                        // "Darker within …" is weighed from tonight, so it waits while the dial holds a later night.
                        if offset==0 { farther(than:park,shortlist:widerList).ownType() }
                        darkArea(all).ownType()
                        // The answer, then the alternatives; then where "within reach" is measured from.
                        more(shown,offset:offset).ownType()
                        StartingPointPanel(heading:best.count>1,askedAbove:!model.startChosen,choose:{ chooseHome=true },nearMe:nearMe).id(Self.startID)
                        fromHome(hero:park,darker:shownDarker(night,offset:offset)).ownType()
                        LookingBackPanel()
                    }
                    extras(hero:best.first).ownType()
                }
                // Less sky above the answer in landscape, where the first screen's height is the dial's.
                .padding(.horizontal,NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).padding(.top,verticalSizeClass == .compact ? 8 : NyxMetrics.pagePadding).readableColumn().coordinateSpace(.named(Self.pageSpace)).ownType()
            }
        }.scrollPosition($pageScroll).scrollDisabled(scrubbing).onPreferenceChange(RiverScrubbingKey.self) { scrubbing=$0 }
        // The height between the bars: `containerSize` already leaves their insets out (iOS 26 and 27); taking
        // them from it again left a 402 pt landscape iPhone a 118 pt page and the dial always at its floor.
        .onScrollGeometryChange(for:Double.self) { $0.containerSize.height } action:{ _,new in pageHeight=new }
        // The loader gives way to the answer (or the calm empty state) in a dissolve, never a cut.
        .animation(NyxMotion.spring(reduced:reduceMotion),value:loading)
        .animation(NyxMotion.spring(reduced:reduceMotion),value:empty)
        // Pulled past the top by a finger, the meteor's star gathers; at rest again, the next pull may launch one.
        .onScrollGeometryChange(for:Double.self) { ShootingStar.gather(overscroll:-($0.contentOffset.y+$0.contentInsets.top)) } action:{ _,new in
            withAnimation(NyxMotion.tracking) { pull.pull=new }
        }
        .onScrollPhaseChange { _,phase in
            withAnimation(NyxMotion.tracking) { pull.interacting = phase == .interacting }
            if phase == .idle { pull.spent=false }
        }
        .restsDecorationWhileScrolling()
        // The fold, read on the scroll view itself so the columns keep it however far the page scrolls.
        .foldSource()
        // `-nyx-scroll 0…1` (DEBUG) opens partway down, for review captures of the starting point.
        .defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) } ?? (DebugScenario.isEnabled("bottom") ? .bottom : .top))
        .onChange(of:toStart) { withAnimation(reduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo(Self.startID,anchor:.center) } }
        }
        // The page, then what follows the dial, then what opens over it and keeps it current: each a type of its own.
        .ownType()
        // ⌘← ⌘→ move the river beside the answer on a wide iPad, else the dial's night.
        .nightKeys(enabled:!empty && (wide || ready)) { delta in if wide { stepRiver(delta) } else { stepDial(delta) } }
        // The sky is the dial's night once a finger lets go of it (`skyNight`).
        .background(NightBackground(seed:model.homeID,score:sky?.score.value,park:sky?.park,night:sky.map { TonightScrub.evening($0.park,tonight:model.tonight($0.park),offset:skyOffset) })).navigationTitle("Tonight").navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection,trigger:dialDetents)
        // The finger lifts: the sky follows to the night it left, on the shared spring (a dissolve without motion).
        .onChange(of:dialDrag==true) { _,now in
            guard !now else { return }
            dragFrom=nil
            if skyNight != dialNight { withAnimation(NyxMotion.spring(reduced:reduceMotion)) { skyNight=dialNight } }
        }
        // A new night (sunrise turned it over): "three nights on" means another night now, so the dial starts at tonight.
        .onChange(of:model.today) { dialNight=0; skyNight=0 }
        // A link asked for Tonight itself (a widget, an essay's "Tonight's darkest place"): tonight on the dial and
        // the page from its top, every time, whether or not a page was pushed over it.
        .onChange(of:commands?.tonightRequest) { _,request in
            guard request != nil else { return }
            dialNight=0; skyNight=0; riverNight=nil
            withAnimation(reduceMotion ? nil : NyxMotion.spring) { pageScroll.scrollTo(edge:.top) }
        }
        // Wide: the river beside the dial follows the night the dial steps to, so a choice made on the river before gives way.
        .onChange(of:dialNight) { riverNight=nil }
        // The nights the dial steps to: what's up each night (the verdict under the dial) worked out off the main thread.
        .task(id:ready ? TonightReach.key(aheadParks) : nil) {
            guard ready else { return }
            await model.prepareWhatsUp((1..<TonightScrub.nights).compactMap { answer(offset:$0,best:best,ahead:aheadParks).first })
        }
            .tabRootToolbar()
            // ⌘R's note says a forecast's time as the pull does, in the answer's own time.
            .environment(\.refreshTimeZone,best.first?.timeZone)
            // The pill and the rows open the night the dial showed when tapped: tonight, or the night it was
            // stepped to (in the route, so a refresh behind the pushed page never moves it back to tonight).
            .navigationDestination(for:ZoomRoute.self) { route in
                let night=route.offset==0 ? nil : TonightScrub.evening(route.park,tonight:model.tonight(route.park),offset:route.offset)
                ParkDetailView(park:route.park,initialDate:night).modifier(ParkTransition(sourceID:route.source,namespace:zoom)).onAppear { ReviewPrompt.noteNightViewed(score:model.night(route.park,on:night).score.value) }
            }
            .ownType()
            .modifier(StartingPointSheets(choosing:$chooseHome,explaining:$explainLocation))
            .parkSaveAlert(isPresented:$saveFailed,journalUnavailable:model.journalUnavailable)
            // Keyed on the places in reach, not the raw fix: a location that moves a few metres, or a
            // catalogue that arrives with nothing new in range, never cancels and re-sends the request.
            // The places a wider radius would add: their nights worked out off the main thread before they are ranked.
            .task(id:TonightReach.key(widerList)) {
                let list=widerList
                guard !list.isEmpty else { return }
                await model.prepareNights(list,count:1)
                if !Task.isCancelled { widerPrepared=TonightReach.key(list) }
            }
            .task(id:loading ? nil : darkerSkyKey(all)) {
                guard let key=darkerSkyKey(all), let from else { return }
                let radius=model.radiusMeters, darkest=DarkerSky.darkestInReach(all)
                let offer=await Task.detached(priority:.utility) { DarkerSky.offer(from:from,radiusMeters:radius,darkestInReach:darkest) }.value
                if !Task.isCancelled { darkerSky=(key,offer) }
            }
            // "Darker on…" weighs each place's next 30 nights, as Best nights does: their astronomy is
            // worked out off the main thread, and the capsule waits for it rather than hitch the first frame.
            .task(id:loading ? nil : TonightReach.key(aheadPool)) {
                let pool=aheadPool
                guard !loading, !pool.isEmpty else { return }
                await model.prepareNights(pool,count:NightPlanner.horizon)
                // Both lines the dial may carry are known before either is shown, so one never gives way to the other.
                await model.prepareShower()
                if !Task.isCancelled { aheadPrepared=TonightReach.key(pool) }
            }
            // The next meteor shower in reach, kept current with the data and the hour.
            .task(id:loading ? nil : model.rankingKey) { if !loading { await model.followShower() } }
            .task(id:TonightReach.key(all,night:model.today)) {
                // Hundreds of places in reach (abroad): the clouds kept for those newly in reach, and tonight at
                // each worked out off the main thread, before ranking them all (the answer waits for them), again
                // once the night turns over.
                await model.prepareReach(all)
                await model.refresh(all)
            }
            // The places just ranked whole and the place they name, kept while the next reach is worked out.
            .onChange(of:whole.map { TonightReach.key($0,night:model.today)+"|"+best.map(\.id).joined(separator:",") },initial:true) { _,key in
                if key != nil, whole != nil { kept=(order,best.first?.id) }
            }
            // The answer here is the one the widgets and Apple Watch follow too (`PlanModel.tonightPickID`):
            // once a starting point is chosen, and never one the loader is about to replace, nor one kept from
            // an earlier radius. Stamped again when the night turns over (`model.today`), so the same place
            // picked again tonight is followed tonight rather than expiring with last night's pick.
            .onChange(of:loading || whole == nil ? nil : TonightPickKey(id:model.startChosen && !empty ? best.first?.id : nil,night:model.today),initial:true) { _,key in
                if let key, DebugScenario.screen == nil { model.tonightPickID=key.id }
            }
            .ownType()
            // Back from the background: where you are may have changed, and so may the sky.
            .onChange(of:scenePhase) { _,phase in
                guard phase == .active, DebugScenario.screen == nil else { return }
                location.refreshIfAuthorized()
                if model.lastRefresh.map({ Date.now.timeIntervalSince($0)>3600 }) ?? true { Task { await model.refresh(candidates) } }
            }
            .overlay(alignment:.top) { PullMeteor(progress:shooting,pull:pull,off:reduceMotion || access.reduceHighlighting).frame(height:170) }
            .sensoryFeedback(.selection,trigger:refreshed)
            .sensoryFeedback(.selection,trigger:goingStops)
            .sensoryFeedback(.impact(weight:.light,intensity:0.8),trigger:found)
            // The double tap is the reveal's last beat, after the landing and any 70/90 pulses.
            .task(id:heroReady ? worthy : nil) { await feelFound(heroReady ? worthy : nil) }
            .measuringWidth($width)
            .refreshable {
                // The shooting star is a highlight: it stays home under Reduce Highlighting Effects.
                if !reduceMotion && !access.reduceHighlighting && shooting==0 {
                    // The gathered star becomes the meteor's head as it leaves (⌘R, with nothing gathered, just launches).
                    withAnimation(ShootingStar.launch) { shooting=1; pull.spent = pull.pull>0 } completion:{ shooting=0 }
                }
                let before=model.forecasts.mapValues(\.updated)
                await model.refresh(candidates,force:true)
                // Said as it is: new forecasts (or ones minutes old), one too recent to ask about again, or saved data and why.
                let outcome=RefreshOutcome.of(model,before:before)
                if outcome == .updated { refreshed+=1 }
                // In the answer's own time, as its "Forecast as of" caption.
                let line=outcome.line(in:best.first?.timeZone ?? .current)
                // The haptic is felt; this is heard, politely, after anything VoiceOver is already saying.
                NightListener.announce(line,priority:.low)
            }
    }
    private func letGo() { goingStops+=1 }
    /// First run, until a starting point is chosen: the question, asked in place, with no permission
    /// up front. The answer below is labelled an example until then.
    private var firstRun: some View {
        // First on the page, under the navigation bar: no horizon rule above it.
        Panel(rule:false) { VStack(alignment:.leading,spacing:14) {
            Text("Where do you start from?").font(.system(.title3,design:.serif)).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
            Text(location.denied ? "Location is off. Choose your city or the park closest to you." : "Nyx measures straight-line distances from there. Until you choose, the night below is an example.").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { firstRunButtons }
                VStack(alignment:.leading,spacing:12) { firstRunButtons }
            }
        } }
    }
    @ViewBuilder private var firstRunButtons: some View {
        if !location.denied {
            Button { nearMe() } label:{ Label("Near me",systemImage:"location") }
                .secondaryAction()
                .accessibilityLabel("Use my location").accessibilityInputLabels([Text("Near me"),Text("Use my location")])
        } else {
            // The way back to location, as the starting-point panel offers once a place is chosen.
            Button { if let url=URL(string:UIApplication.openSettingsURLString) { openURL(url) } } label:{ Label("Settings",systemImage:"gear") }
                .secondaryAction().accessibilityLabel("Turn on location in Settings")
        }
        Button { chooseHome=true } label:{ Label("Choose a starting point",systemImage:"mappin.and.ellipse") }
            .secondaryAction().accessibilityInputLabels([Text("Choose a starting point"),Text("Choose a city"),Text("Choose a park")])
    }
    /// Where the starting point and its radius are set (`StartingPointPanel`), for the answer's line to lead to.
    private static let startID="startingPoint"
    /// The hero dial's side at accessibility sizes: the numeral stays over 80 pt inside it.
    private static let accessibleDial=200.0
    nonisolated private static let pageSpace="tonightPage"
    /// The hero dial's height: 240 pt, or on an iPhone in landscape what is left of the first screen
    /// under the park's pill (or beside it), so the dial and its band word clear the tab bar when the
    /// page opens, with a closure line under the dial (`closure`, its height) whole above the bar too.
    /// Short of `inside`, the smallest dial that keeps its word inside beside the score
    /// (`CelestialGauge.compactLabelsFrom`, at most the compact cap), the dial is that size when the first
    /// screen still shows it down to its units, 12 pt clear of the tab bar's soft edge (`unitsDepth`; the
    /// page scrolls to the times under its ends); otherwise never under 160 pt, the words below a smaller
    /// ring, unless the page itself is shorter. That shortfall is the dial beside the pill's: stacked, the
    /// pill has already gone beside wherever the whole dial would not fit (`pillBeside`). Within a point of
    /// it, the dial is the one that keeps its words inside, as `pillBeside` rounds the room up to stay stacked.
    nonisolated static func dialHeight(compact:Bool,page:Double,top:Double,inside:Double = .infinity,closure:Double=0)->Double {
        guard compact, page>0 else { return 240 }
        let need=inside.isFinite ? min(inside,CelestialGauge.compactCap) : inside
        let room=page-top-12-(closure>0 ? closure+heroSpacing : 0), fit=room.rounded(.down)
        if fit<need, room.rounded(.up)>=need || (closure==0 && fit>=need*unitsDepth) { return need }
        return min(240,max(min(160,(page-20).rounded(.down)),fit))
    }
    /// How far down a dial with its words inside its units reach, as a share of its side: the rest is the
    /// ring's open ends and the times hung under them.
    nonisolated static let unitsDepth=0.85
    /// The space between the hero's lines: the context, the pill, the dial and a closure.
    nonisolated static let heroSpacing=10.0
    /// A step either side of the dial's ring (`StepsBeside.flank`): a round of glass this wide, as the pill's
    /// toggle, and the least room for it there, 8 pt clear of the ring.
    nonisolated static let flankSide=52.0
    nonisolated static let flankWidth=60.0
    /// An iPhone in landscape: whether the pill goes beside the dial rather than above it. Stacked, the
    /// dial would start at `stackedTop`; there it needs room for the whole dial that keeps its words inside
    /// (`inside`, at most the compact cap), its times included, 12 pt clear of the tab bar's edge, and with
    /// a closure line (`closure`, its height) the closure under it too, in whole points as the dial is
    /// sized (an iPhone 18 Pro Max at the default size has that room to a fraction of a point). Short of
    /// that, the pill, the closure and the context take the left column and the dial the right, from the hero's top.
    nonisolated static func pillBeside(page:Double,stackedTop:Double,inside:Double,closure:Double=0)->Bool {
        guard page>0 else { return false }
        let need=min(inside,CelestialGauge.compactCap)
        return (page-stackedTop-12-(closure>0 ? heroSpacing+closure : 0)).rounded(.up)<need
    }
    /// How the night steps and the way back stand in the column beside the dial: in words, a row each
    /// (`apart`), or as one row of glyphs (`glyphs`), Previous, the way back and Next; or, the column full,
    /// as glyphs either side of the dial's ring (`flank`), Previous and the way back before it, Next after it.
    nonisolated enum StepsBeside: Equatable { case apart, glyphs, flank }
    /// What of the context line stands in the column beside the dial: all of it (`whole`), the night alone
    /// (`day`, the whole line after the hero), or nothing (`after`, the whole line after the hero).
    nonisolated enum ContextBeside: Equatable { case whole, day, after }
    /// Beside the dial, the first arrangement that keeps the column whole above the tab bar's edge (`room`),
    /// under the pill and any closure (`column`): the steps and the way back in words with the whole context,
    /// then with the night alone (`day`, its height), then as glyphs with either, and only then with no
    /// context in the column; else the last. `glyphs` is nil where there are no steps to set as glyphs.
    /// Where the dial's ring leaves room either side for a glyph (`flank`, accessibility sizes), a column too
    /// full even for those (a name on three lines, a long closure on an iPhone SE) sets them beside the ring
    /// instead, so neither the name nor the closure gives way, and the closure stays right under the pill.
    /// So the way back and the steps stay on the first screen, and the night in view, wherever they can.
    nonisolated static func stepsBeside(room:Double,column:Double,context:Double,day:Double,apart:Double,glyphs:Double?,flank:Bool=false)->(steps:StepsBeside,context:ContextBeside) {
        let order:[(StepsBeside,ContextBeside)]=[(.apart,.whole),(.apart,.day),(.glyphs,.whole),(.glyphs,.day),(.apart,.after),(.glyphs,.after),(.flank,.whole),(.flank,.day),(.flank,.after)]
        let offered=order.filter { switch $0.0 { case .apart: true; case .glyphs: glyphs != nil; case .flank: flank } }
        guard room>0, let last=offered.last else { return (.apart,.whole) }
        let fits={ (way:(StepsBeside,ContextBeside)) in
            let line=switch way.1 { case .whole: context; case .day: day; case .after: 0.0 }
            let steps=switch way.0 { case .apart: heroSpacing+apart; case .glyphs: heroSpacing+(glyphs ?? apart); case .flank: 0.0 }
            return (column+(line>0 ? heroSpacing+line : 0)+steps).rounded(.down)<=room
        }
        let way=offered.first(where:fits) ?? last
        return (way.0,way.1)
    }
    /// The answer's line, and the way to what it names: a tap moves the page to the starting point and
    /// its radius, which sit below the answer and its alternatives.
    private func reachLine(_ park:Park,day:String,outscored:Bool)->some View {
        Button { toStart+=1 } label:{
            // The small arrow says the line leads somewhere; the target reaches 44 pt without moving the line.
            HStack(alignment:.firstTextBaseline,spacing:5) {
                answerLine(day:day,outscored:outscored)
                if !typeSize.isAccessibilitySize { Image(systemName:"arrow.down").font(.caption2.weight(.semibold)).accessibilityHidden(true) }
            }
            .eyebrow().padding(.vertical,14).contentShape(Rectangle()).padding(.vertical,-14)
        }.buttonStyle(.plain)
        // Outside the eyebrow's capitals, so VoiceOver and Braille get the line and its hint in sentence case.
        .accessibilityLabel(reachLabel(day:day,outscored:outscored))
        .accessibilityHint("Shows the starting point and radius.")
    }
    /// The answer's line as VoiceOver and Braille read it at every size: the night, then where from, as the
    /// two lines read at accessibility sizes.
    private func reachLabel(day:String,outscored:Bool)->String {
        let radius=SearchRadius.label(model.radiusMeters)
        let reach = !model.startChosen ? String(localized:"Example: from \(model.originName)")
            : outscored ? String(localized:"First choice within \(radius)") : String(localized:"Darkest within \(radius)")
        return String(localized:"\(day), \(reach)")
    }
    /// The line above the answer, all data: the night, and where "in reach" is measured from.
    /// Never "nearby" for a starting park or city; an example until a starting point is chosen.
    /// At accessibility sizes the two facts stack as two lines, with no "·" left dangling at a wrap.
    /// The first choice and not the darkest where a park that closes every night scores higher (`TonightReach.outscoredByClosingPark`).
    @ViewBuilder private func answerLine(day:String,outscored:Bool)->some View {
        let radius=SearchRadius.label(model.radiusMeters)
        if typeSize.isAccessibilitySize {
            VStack(spacing:4) {
                Text(day)
                if !model.startChosen { Text("Example: from \(model.originName)") } else if outscored { Text("First choice within \(radius)") } else { Text("Darkest within \(radius)") }
            }.accessibilityElement(children:.combine)
        } else if !model.startChosen { Text("\(day) · Example: from \(model.originName)") }
        // The card below names where from ("From Joshua Tree", "Near me") and how it is measured.
        else if outscored { Text("\(day) · First choice within \(radius)") } else { Text("\(day) · Darkest within \(radius)") }
    }
    /// The places a wider radius would add, when the answer is thin (fewer than three parks in
    /// reach, or a bright sky at the best of them); empty otherwise. Abroad, a shortlist.
    private func widerShortlist(than best:Park?,inReach current:[Park])->[Park] {
        guard model.radiusMeters<SearchRadius.wider(), current.count<3 || (best?.bortleEstimate ?? 9)>=5 else { return [] }
        let inReach=Set(current.map(\.id))
        let wide=reach(radiusMeters:SearchRadius.wider()).places.filter { !inReach.contains($0.id) }
        return model.shortlist(wide)
    }
    /// A thin answer points to the darkest park within 500 miles (800 km) when it scores higher
    /// tonight. A tap widens the radius. Ranked only once the shortlist's nights have been worked
    /// out off the main thread (`widerPrepared`); until then nothing is offered.
    @ViewBuilder private func farther(than best:Park?,shortlist:[Park])->some View {
        let wider=SearchRadius.wider()
        if !shortlist.isEmpty, widerPrepared==TonightReach.key(shortlist) {
            let bestScore=best.map { model.night($0).score.value } ?? -1
            if let far=model.ranked(shortlist).first, !far.closesAtNight,
               model.night(far).score.value>bestScore {
                Button { withAnimation(reduceMotion ? nil : NyxMotion.spring) { model.radiusMeters=wider } } label:{
                    HStack(spacing:8) {
                        // At the largest text sizes a shorter line, without the mark: the whole one took five lines.
                        if typeSize.isAccessibilitySize {
                            Text("Within \(SearchRadius.label(wider)): \(far.shortName), \(model.night(far).score.value)",comment:"Button on Tonight at the largest text sizes, short for 'Darker within 500 mi: Big Bend, 91 tonight'. A distance, a place and its darkness score tonight. Tapping widens the search to that distance.").multilineTextAlignment(.leading)
                        } else {
                            Image(systemName:"circle.dashed").imageScale(.small).accessibilityHidden(true)
                            Text("Darker within \(SearchRadius.label(wider)): \(far.shortName), \(model.night(far).score.value) tonight").multilineTextAlignment(.leading)
                        }
                        Image(systemName:"chevron.forward").imageScale(.small).font(.caption.weight(.semibold)).accessibilityHidden(true)
                    }
                }.buttonStyle(.capsuleAction).frame(maxWidth:.infinity)
                .accessibilityLabel("Darker within \(SearchRadius.label(wider)): \(far.shortName), \(model.night(far).score.value) tonight")
                // Voice Control answers to what is shown, whichever line that is.
                .accessibilityInputLabels([Text("Darker within \(SearchRadius.label(wider)): \(far.shortName), \(model.night(far).score.value) tonight"),Text("Within \(SearchRadius.label(wider)): \(far.shortName), \(model.night(far).score.value)"),Text(verbatim:far.shortName)])
                .accessibilityHint("Widens the radius to \(SearchRadius.label(wider)).")
            }
        }
    }
    /// What the nearest dark sky depends on: where from (to about 100 m), the radius, and the darkest
    /// class in reach. Nil before there is a starting point or when a place in reach is dark already.
    private func darkerSkyKey(_ all:[Park])->String? {
        guard let from else { return nil }
        let darkest=DarkerSky.darkestInReach(all)
        guard DarkerSky.needed(darkestInReach:darkest) != nil else { return nil }
        return String(format:"%.3f,%.3f,%.0f,%d",from.latitude,from.longitude,model.radiusMeters,darkest ?? 0)
    }
    /// The nearest dark sky (`DarkerSkyPanel`) once worked out for what is in reach now; nothing
    /// while it is being worked out, so a stale pointer never shows beside a new answer.
    @ViewBuilder private func darkArea(_ all:[Park])->some View {
        if let darkerSky, darkerSky.key==darkerSkyKey(all), let offer=darkerSky.offer { DarkerSkyPanel(offer:offer) }
    }
    /// Wide iPad: where, then when. The answer's park and its next thirty nights beside it, with the
    /// chosen night one tap away. While the dial holds a later night (`held`), the river is that night's
    /// park with that night chosen, so the two never show different places. (On iPhone the river lives
    /// on the park's page.)
    private func ahead(_ park:Park,held:Date?=nil)->some View {
        let tonight=model.tonight(park), nights=model.nights(park,from:tonight,count:NightPlanner.horizon)
        let picked=riverNight?.night(at:park) ?? held
        let chosen=picked.flatMap { id in nights.first { $0.id==id } }
        return Panel { VStack(alignment:.leading,spacing:14) {
            TimeRiver(nights:nights,selected:Binding(get:{ chosen?.id ?? tonight },set:{ riverNight=RiverChoice(parkID:park.id,night:$0) }),outlooks:model.outlooks(nights),markers:model.markers(nights))
            if let chosen, chosen.id != tonight {
                capsule(text:String(localized:"Open \(park.dayLabel(chosen.id)) at \(park.shortName)"),hint:Text("Opens that night at the park.")) { ParkDetailView(park:park,initialDate:chosen.id) } icon:{ Image(systemName:"moon.stars").imageScale(.small) }
            }
        } }
    }
    /// The next seven nights across the parks in reach (`WeekAcrossParks`), wide windows only.
    private var weekAcross: some View {
        let radius=SearchRadius.label(model.radiusMeters)
        let reach=location.latitude != nil ? String(localized:"within \(radius) of you") : String(localized:"within \(radius) of \(model.originName)")
        // Abroad the weeks are the darkest tonight of every place in reach, and the caption says so.
        let inReach=model.placesInReach(), pool=aheadPool
        let closures=Dictionary(pool.compactMap { park in model.closure(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
        return WeekAcrossParksPanel(week:.make(pool.map { model.nights($0,from:model.tonight($0),count:WeekAcrossParks.nights) },closures:closures),reach:reach,inReach:inReach.world ? inReach.places.count : nil)
    }
    /// The places whose coming nights are looked at (the darker night ahead, the week across parks):
    /// all of them in the US as before; abroad, the twelve best tonight, so a radius of hundreds of
    /// places never asks for thousands of nights.
    private var aheadPool:[Park] {
        let order=ranked(candidates)
        return reach().world ? Array(order.prefix(TonightReach.aheadSize)) : order
    }
    /// Nothing in reach. Once the catalogue is read, nothing of any kind is (from a US starting point too,
    /// `TonightReach` weighs every place when no national park is in range); before, only the parks were looked at.
    private var emptyMessage:LocalizedStringKey {
        guard !model.catalog.isEmpty else {
            return "No national parks fall inside this radius. Widen it or choose a different starting point."
        }
        return "No parks or dark-sky places fall inside this radius. Widen it or choose a different starting point."
    }
    private func stepRiver(_ delta:Int) {
        // The river's own park and night: the dial's held night when it holds one (`ahead(_:held:)`).
        let best=best(candidates)
        let held=dialNight>0 ? answer(offset:dialNight,best:best,ahead:aheadPool).first : nil
        guard let park=held?.park ?? best.first else { return }
        let tonight=model.tonight(park), current=riverNight?.night(at:park) ?? held?.id ?? tonight
        let next=park.date(current,addingDays:delta)
        guard next>=tonight, next<park.date(tonight,addingDays:NightPlanner.horizon) else { return }
        withAnimation(reduceMotion ? nil : NyxMotion.spring) { riverNight=RiverChoice(parkID:park.id,night:next) }
    }
    /// The answer for the night `offset` nights after tonight: the places in reach ranked for that night,
    /// at most five, each place's night in its own time zone. Tonight ranks the page's pool (`best`);
    /// a later night the places whose coming nights are already worked out (`aheadPool`). Every night
    /// is one the model keeps (`PlanModel.night`), so a step is a sort of memoised nights, not astronomy.
    private func answer(offset:Int,best:[Park],ahead:[Park])->[Night] {
        guard offset>0 else { return best.map { model.night($0) } }
        return Array(NightPlanner.ranked(ahead.map { model.night($0,on:TonightScrub.evening($0,tonight:model.tonight($0),offset:offset)) }).prefix(5))
    }
    private func hero(_ night:Night,others:[Night],offset:Int,ready:Bool)->some View {
        let park=night.park
        let large=typeSize.isAccessibilitySize, later=offset>0
        // The first line is the answer's own context: the night, and from where. At accessibility sizes
        // it follows the dial and the closure, so the park, its score and any closure come first.
        // Another night than tonight is said in starlight, so the held night reads as chosen, not as the default.
        // Every park in reach that closes at night, on the dial's night.
        let closing=candidates.filter(\.closesAtNight).map { place in later ? model.night(place,on:TonightScrub.evening(place,tonight:model.tonight(place),offset:offset)) : model.night(place) }
        let outscored=TonightReach.outscoredByClosingPark((night.score.value,park.closesAtNight),places:closing.map { ($0.score.value,true) })
        let context=reachLine(park,day:park.dayLabel(night.id),outscored:outscored)
            .foregroundStyle(later ? palette.ink : palette.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
        // A forecast older than the age at which clouds are asked for again says when it is from.
        let stale=night.score.hasForecast ? night.forecastUpdated.flatMap { model.forecastIsStale($0) ? $0 : nil } : nil
        let closure=park.nps == nil ? nil : model.closure(park)
        // A closure is the one line here that must never be lost in the sky: straight under the score
        // (or the pill, beside the dial), as on the park's page, on a dark scrim.
        // At accessibility sizes in landscape the first screen may show only its first line, so that line
        // says "Closure alert" in words rather than leaving the warning to the glyph.
        let compact=verticalSizeClass == .compact
        let underScore=AccessLine.lines(park,closure:closure,danger:model.danger(park)).underScore
        let accessLines=AccessLabels(lines:underScore,prominence:.hero,named:compact && large)
        let scores=Dictionary(others.map { ($0.park.id,$0.score.value) },uniquingKeysWith:{ first,_ in first })
        // The park as a glass pill; the other parks in reach grow out of it (`ParkPillPicker`), scored for the dial's night.
        let pill=ParkPillPicker(park:park,others:others.map(\.park),score:{ scores[$0.id] ?? model.night($0).score.value },zoom:zoom,night:later ? park.dayLabel(night.id) : nil,offset:offset,rowHeight:{ besideFit.pill=$0 })
        let range=CelestialGauge.modelRange(model.outlook(night),basis:night.basis)
        // An iPhone in landscape: the pill beside the dial when, stacked, the dial that keeps its words inside
        // would not stand whole above the tab bar with any closure under it (`pillBeside`), and always at
        // accessibility sizes, where the wrapped name and its toggle leave the dial no room and a dial small
        // enough to fit would take the numeral under 80 pt.
        let beside=compact && (large || (!wide && Self.pillBeside(page:pageHeight,stackedTop:heroFit.stackedTop,inside:CelestialGauge.compactLabelsFrom(band:bandSize),closure:underScore.isEmpty ? 0 : heroFit.closure)))
        // Beside the dial, the step buttons and the way back follow the context in the column, in words where
        // the column has the room above the tab bar; short of that, the column keeps only the night of the
        // context (the whole line after the hero), the steps become one row of glyphs, and last the context
        // leaves the column, so the way back stays in view; a column full even then sets them either side of
        // the dial's ring, where it leaves the room (`stepsBeside`).
        let steps=ready && access.preferSteps
        let flank=large && besideFit.ring>0 && (besideFit.side-besideFit.ring)/2>=Self.flankWidth
        let fit=beside && (steps || later) ? Self.stepsBeside(room:pageHeight-heroFit.top-12,column:besideFit.pill+(closure == nil ? 0 : Self.heroSpacing+besideFit.closure),context:besideFit.context,day:besideFit.day,apart:besideFit.apart,glyphs:steps ? besideFit.glyphs : nil,flank:flank) : (steps:StepsBeside.apart,context:ContextBeside.whole)
        let dayLine=Text(park.dayLabel(night.id)).eyebrow().foregroundStyle(later ? palette.ink : palette.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
        return VStack(spacing:Self.heroSpacing) {
            if beside {
                // The pill, any closure and the context on the left, the dial on the right with all the page's
                // height. Top-aligned, so the list of other parks opening under the pill never moves the dial.
                // VoiceOver and Switch Control read them as stacked, not by where they stand: the pill, the context,
                // the dial, then its closure, steps and way back, by their sort priorities as siblings in one
                // container (`BesideDial` sets each in its column, so no column groups them).
                BesideDial(spacing:Self.heroSpacing,gap:20,ring:besideFit.ring) {
                    pill.accessibilityElement(children:.contain).accessibilitySortPriority(5).layoutValue(key:BesideDial.Row.self,value:0)
                    switch fit.context {
                    case .whole: context.accessibilitySortPriority(4).layoutValue(key:BesideDial.Row.self,value:2)
                    // The night alone is for the eye: VoiceOver hears it in the dial's value and in the whole context after the hero.
                    case .day: dayLine.accessibilityHidden(true).layoutValue(key:BesideDial.Row.self,value:2)
                    case .after: EmptyView()
                    }
                    // Its column's width and its ring's side, for the glyphs either side of the ring.
                    dial(night,basis:night.noForecastSentence,range:range,offset:offset,ready:ready,beside:true,closure:0).ownType().frame(maxWidth:.infinity)
                        .onGeometryChange(for:Double.self) { $0.size.width } action:{ besideFit.side=$0 }
                        .onPreferenceChange(GaugeRingSideKey.self) { besideFit.ring=$0 }
                        .accessibilitySortPriority(3)
                    if !underScore.isEmpty { accessLines.onGeometryChange(for:Double.self) { $0.size.height } action:{ besideFit.closure=$0 }.accessibilitySortPriority(2).layoutValue(key:BesideDial.Row.self,value:1) }
                    if steps || later {
                        // Either side of the ring they move with the dial as the page scrolls.
                        besideSteps(offset,steps:steps,back:later,way:fit.steps).modifier(DepthParallax(depth:fit.steps == .flank ? 0.08 : 0))
                            .accessibilityElement(children:.contain).accessibilitySortPriority(1).layoutValue(key:BesideDial.Row.self,value:fit.steps == .flank ? BesideDial.flank : 3)
                    }
                    // Each way of setting the steps, and the context, measured at the column's width.
                    if steps || later {
                        VStack(spacing:0) {
                            context.onGeometryChange(for:Double.self) { $0.size.height } action:{ besideFit.context=$0 }
                            dayLine.onGeometryChange(for:Double.self) { $0.size.height } action:{ besideFit.day=$0 }
                            besideSteps(offset,steps:steps,back:later,way:.apart).onGeometryChange(for:Double.self) { $0.size.height } action:{ besideFit.apart=$0 }
                            if steps { besideSteps(offset,steps:true,back:later,way:.glyphs).onGeometryChange(for:Double.self) { $0.size.height } action:{ besideFit.glyphs=$0 } }
                        }
                        .fixedSize(horizontal:false,vertical:true).hidden().accessibilityHidden(true)
                        .layoutValue(key:BesideDial.Row.self,value:BesideDial.twin)
                    }
                }
                .accessibilityElement(children:.contain).ownType()
                if fit.context != .whole { context }
            } else {
                if !large { context }
                pill
                dial(night,basis:night.noForecastSentence,range:range,offset:offset,ready:ready,beside:false,closure:underScore.isEmpty ? 0 : heroFit.closure).ownType()
                accessLines
                // Switch Control and "prefers action slider alternative": the nights a button at a time.
                if ready && access.preferSteps { dialSteps(offset) }
                // A later night is held after the finger lifts, with the way back right under it.
                if later { backToTonight }
                if large { context }
            }
            // The rest in the park page's order (`NightNotes`), the alerts in Tonight's own words.
            NightNotes(night:night,isTonight:!later,range:range) { alerts(park,closure:closure,stale:stale).ownType() }
            // "Darker on…", an eclipse or shower ahead, and field mode are tonight's: weighed against tonight
            // and said from it, they would contradict a later night on the dial, so they wait for its return.
            if !later {
                nudge(park:park,tonight:night,listed:Set(others.map(\.park.id))).ownType()
                fieldOffer(best:park).ownType()
            }
        }.frame(maxWidth:.infinity)
        // What `pillBeside` weighs is measured as it would stand stacked, at the hero's whole width, in either
        // layout: hidden twins of the context, the pill and a closure. Measured in the column beside the dial,
        // where they wrap to more lines, a hero once beside would stay beside after the text grows smaller.
        .background(alignment:.top) {
            if compact && !large {
                VStack(spacing:0) {
                    context.onGeometryChange(for:Double.self) { $0.size.height } action:{ heroFit.context=$0 }
                    ParkPillPicker(park:park,others:others.map(\.park),score:{ scores[$0.id] ?? 0 },zoom:twinZoom,rowHeight:{ heroFit.pill=$0 })
                    if !underScore.isEmpty { AccessLabels(lines:underScore,prominence:.hero).onGeometryChange(for:Double.self) { $0.size.height } action:{ heroFit.closure=$0 } }
                }
                .fixedSize(horizontal:false,vertical:true).hidden().accessibilityHidden(true)
            }
        }
        .onGeometryChange(for:Double.self) { $0.frame(in:.named(Self.pageSpace)).minY } action:{ heroFit.top=$0 }
    }
    /// The dial, which steps through the coming nights under a sideways drag (`dialScrub`), VoiceOver's
    /// swipe up or down, or the step buttons. Nothing steps until the places' nights are ready (`ready`).
    /// `beside`: the pill is beside it, in landscape; `closure`: the height of a closure line under it.
    private func dial(_ night:Night,basis:String?,range:ClosedRange<Int>?,offset:Int,ready:Bool,beside:Bool,closure:Double)->some View {
        let large=typeSize.isAccessibilitySize
        return CelestialGauge(score:night.score.value,hasForecast:night.score.hasForecast,spokenBasis:basis,
                              revealKey:revealKey(night),range:range,night:model.ring(night)) { heroSettledKey=$0 }
            // At accessibility sizes the dial is held at 200 pt, so the numeral stays over 80 pt and the park's
            // pill and the score share the first screen (beside each other in landscape, where the dial and its
            // band word also keep to the page's height).
            .environment(\.gaugeAccessibleMax,Self.accessibleDial)
            .environment(\.gaugeAccessibleHeight,large && beside && pageHeight>0 ? max(0,pageHeight-dialTop-12) : .infinity)
            .frame(height:large ? nil : wide ? 300 : Self.dialHeight(compact:verticalSizeClass == .compact,page:pageHeight,top:dialTop,inside:CelestialGauge.compactLabelsFrom(band:bandSize),closure:closure))
            .onGeometryChange(for:Double.self) { $0.frame(in:.named(Self.pageSpace)).minY } action:{ dialTop=$0 }
            .modifier(DepthParallax(depth:0.08))
            .contentShape(Rectangle())
            .gesture(DialPan(enabled:ready) { dialScrub($0) })
            // VoiceOver steps the nights without the drag: the value is the night, the place and its score.
            .accessibilityValue(TonightScrub.spokenValue(night,tonight:offset==0))
            .accessibilityHint(ready ? Text("Steps through the next two weeks of nights, each with its first choice in reach.") : Text(verbatim:""))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: stepDial(1)
                case .decrement: stepDial(-1)
                @unknown default: break
                }
            }
            // Found once, then out of the way: the first step closes it. Not in night vision, where it would be
            // the brightest thing on the screen, nor before a starting point, while the first-run question leads.
            .popoverTip(ready && model.startChosen && !palette.nightVision && (DebugScenario.screen == nil || DebugScenario.isEnabled("dial-tip")) ? dialTip : nil)
            // While a finger scrubs the dial the page holds still, as for the river.
            .preference(key:RiverScrubbingKey.self,value:dialDrag==true)
    }
    /// A mostly sideways drag across the dial steps a night every `TonightScrub.pitch` points: toward the
    /// leading edge for later nights, which come in from the trailing edge as pages do. Measured on the
    /// screen, so the dial shifting under the finger (a longer name in the pill) never steps a night.
    private func dialScrub(_ translation:CGSize?) {
        guard let translation else { dialDrag=nil; return }
        if dialDrag == nil { dialDrag=true }
        let from=dragFrom ?? dialNight
        if dragFrom==nil { dragFrom=from }
        chooseNight(TonightScrub.offset(from:from,translation:translation.width,rightToLeft:layoutDirection == .rightToLeft))
    }
    /// One step, from VoiceOver, a key or a button; nothing until the places' nights are ready.
    private func stepDial(_ delta:Int) {
        guard aheadPrepared==TonightReach.key(aheadPool) else { return }
        chooseNight(dialNight+delta)
    }
    /// The dial moves to a night: the numeral sweeps there on the shared spring (`CelestialGauge`), or
    /// dissolves under Reduce Motion, with one light tick per night. A finger keeps the sky until it lifts.
    private func chooseNight(_ offset:Int) {
        let next=TonightScrub.clamp(offset)
        guard next != dialNight else { return }
        withAnimation(NyxMotion.spring(reduced:reduceMotion)) {
            dialNight=next
            if dialDrag != true { skyNight=next }
        }
        dialDetents+=1
        if !dialTipDone { dialTipDone=true; dialTip.invalidate(reason:.actionPerformed) }
    }
    /// The way back from a held night: starlight glass under the dial, as the page's other actions.
    private var backToTonight: some View {
        Button { chooseNight(0) } label:{
            HStack(spacing:8) {
                Image(systemName:"arrow.uturn.backward").imageScale(.small).accessibilityHidden(true)
                Text("Back to tonight").multilineTextAlignment(.leading)
            }
        }.buttonStyle(.capsuleAction).padding(.top,4)
        .accessibilityInputLabels([Text("Back to tonight"),Text("Tonight")])
    }
    /// Beside the dial in landscape: the steps (`steps`) and the way back (`back`) as `stepsBeside` sets
    /// them. As glyphs, one row of equal buttons, each still named in words for VoiceOver and Voice Control;
    /// either side of the ring, Previous over the way back before it and Next after it, centred on its height
    /// (`BesideDial` gives them the ring's), the ring itself left to the dial's drag.
    @ViewBuilder private func besideSteps(_ offset:Int,steps:Bool,back:Bool,way:StepsBeside)->some View {
        let first=offset<=0, last=offset>=TonightScrub.last
        if way == .flank {
            HStack(spacing:0) {
                VStack(spacing:Self.heroSpacing) {
                    if steps { flankGlyph("Previous night",symbol:"chevron.backward",muted:first) { stepDial(-1) }.disabled(first) }
                    if back {
                        flankGlyph("Back to tonight",symbol:"arrow.uturn.backward",muted:false,scale:.small) { chooseNight(0) }
                            .accessibilityInputLabels([Text("Back to tonight"),Text("Tonight")])
                    }
                }
                .frame(maxWidth:.infinity)
                Color.clear.frame(width:besideFit.ring).allowsHitTesting(false).accessibilityHidden(true)
                VStack {
                    if steps { flankGlyph("Next night",symbol:"chevron.forward",muted:last) { stepDial(1) }.disabled(last) }
                }
                .frame(maxWidth:.infinity)
            }
            .frame(maxHeight:.infinity)
            .accessibilityElement(children:.contain)
        } else if way == .apart || !steps {
            VStack(spacing:Self.heroSpacing) {
                if steps { dialSteps(offset) }
                if back { backToTonight }
            }
        } else {
            HStack(spacing:12) {
                Button { stepDial(-1) } label:{ glyph("Previous night",symbol:"chevron.backward").foregroundStyle(first ? palette.muted : palette.ink) }.disabled(first)
                if back {
                    Button { chooseNight(0) } label:{ glyph("Back to tonight",symbol:"arrow.uturn.backward") }
                        .accessibilityInputLabels([Text("Back to tonight"),Text("Tonight")])
                }
                Button { stepDial(1) } label:{ glyph("Next night",symbol:"chevron.forward").foregroundStyle(last ? palette.muted : palette.ink) }.disabled(last)
            }
            .fixedSize(horizontal:false,vertical:true)
            .secondaryAction().font(.subheadline.weight(.medium))
            .accessibilityElement(children:.contain)
        }
    }
    /// A step either side of the dial's ring: the glyph on a round of glass, as the pill's toggle, its words its name.
    /// A step that cannot be taken is set in the muted ink; the way back's wider glyph a size smaller, as in its capsule.
    private func flankGlyph(_ title:LocalizedStringKey,symbol:String,muted:Bool,scale:Image.Scale = .medium,action:@escaping ()->Void)->some View {
        Button(action:action) {
            Label(title,systemImage:symbol).labelStyle(.iconOnly).imageScale(scale).font(.subheadline.weight(.semibold)).foregroundStyle(muted ? palette.muted : palette.ink)
                .frame(width:Self.flankSide,height:Self.flankSide).contentShape(Circle()).nyxGlass(Circle(),role:.pill)
        }.buttonStyle(.plain)
    }
    /// A step in the row of glyphs beside the dial: the glyph shown, its words its name.
    private func glyph(_ title:LocalizedStringKey,symbol:String)->some View {
        Label(title,systemImage:symbol).labelStyle(.iconOnly).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    /// Previous and next night as buttons, side by side or stacked at accessibility sizes. A step that
    /// cannot be taken is set in the muted ink, which keeps its contrast in night vision. Side by side the two
    /// are one height, their words centred, when one wraps (a narrow column beside the dial in landscape).
    private func dialSteps(_ offset:Int)->some View {
        let layout=typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:12))
        let first=offset<=0, last=offset>=TonightScrub.last
        let words:TextAlignment=typeSize.isAccessibilitySize ? .leading : .center
        return layout {
            Button { stepDial(-1) } label:{ Label { Text("Previous night").multilineTextAlignment(words) } icon:{ Image(systemName:"chevron.backward") }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(first ? palette.muted : palette.ink) }.disabled(first)
            Button { stepDial(1) } label:{ Label { Text("Next night").multilineTextAlignment(words) } icon:{ Image(systemName:"chevron.forward") }.frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(last ? palette.muted : palette.ink) }.disabled(last)
        }
        .fixedSize(horizontal:false,vertical:true)
        .secondaryAction().font(.subheadline.weight(.medium))
        .accessibilityElement(children:.contain)
    }
    /// The park's alerts under the answer, with the forecast's age when it is old. A place the Park
    /// Service does not run: Nyx cannot see its closures, and says so. Nothing listed beyond a closure
    /// already said under the dial: the age alone. A danger alert: its own line (`DangerLabel`). Alerts
    /// listed: they and the age share one quiet caption, the safety cue kept. Otherwise the alerts' summary.
    @ViewBuilder private func alerts(_ park:Park,closure:String?,stale:Date?)->some View {
        if park.nps == nil {
            if let stale { forecastAsOf(park,stale) }
            UnknownClosuresNote(park:park,compact:true).padding(.horizontal,12)
        }
        else if closure != nil { if let stale { forecastAsOf(park,stale) } }
        // A danger alert where no closure stands: safety, in ink with its own mark, never the quiet caption.
        else if let danger=model.danger(park) {
            if let stale { forecastAsOf(park,stale) }
            DangerLabel(danger,centered:true).padding(.horizontal,12)
        }
        else if let listed=model.alertFacts(park) { CaveatLine(facts:listed+(stale.map { [String(localized:"forecast from \(park.timestamp($0))")] } ?? [])).padding(.horizontal,12) }
        else {
            if let stale { forecastAsOf(park,stale) }
            Text(model.alertSummary(park)).font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.center).padding(.horizontal,12)
        }
    }
    private func forecastAsOf(_ park:Park,_ updated:Date)->some View {
        Text("Forecast as of \(park.timestamp(updated))").font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.center)
    }
    /// The hero dial's reveal key for a park's night.
    private func revealKey(_ night:Night)->String {
        ScoreReveals.key(parkID:night.park.id,night:night.park.isoDay(night.id),score:night.score.value)
    }
    /// Tonight's answer when a reminder would announce it (`NotificationScheduler.worthAReminder`),
    /// as "park-day"; nil otherwise, and until a starting point is chosen.
    private func worthyNight(_ best:Park?,empty:Bool,loading:Bool)->String? {
        guard model.startChosen, !loading, !empty, let park=best else { return nil }
        let night=model.night(park)
        return NotificationScheduler.worthAReminder(night) ? park.id+"-"+park.isoDay(night.id) : nil
    }
    /// The haptic vocabulary's subtle double tap, once per park and night, 0.8 s after the gauge
    /// has settled (0.6 s without motion), so it never overlaps the count-up's pulses.
    private func feelFound(_ key:String?) async {
        guard let key, DebugScenario.screen == nil, !FoundNights.felt(key) else { return }
        try? await Task.sleep(for:.seconds(reduceMotion ? 0.6 : 0.8))
        guard !Task.isCancelled else { return }
        FoundNights.note(key)
        found+=1
        try? await Task.sleep(for:.milliseconds(120))
        found+=1
    }
    /// The other places in reach for the dial's night, each row's week starting from it.
    @ViewBuilder private func more(_ shown:[Night],offset:Int)->some View {
        if shown.count>1, let first=shown.first {
            if offset>0 { Eyebrow(text:"Other dark places in reach on \(first.park.dayLabel(first.id))") } else { Eyebrow(text:"Other dark places in reach") }
            // Rows and hairlines in their own stack, as on Parks: the page's spacing would double each gap.
            let last=NightPlanner.partedAtNight(Array(shown.dropFirst())) { $0.park }.last.first?.park.id
            VStack(spacing:0) {
                ForEach(Array(shown.dropFirst()),id:\.park.id) { night in
                    let park=night.park
                    if park.id==last { ListedLastHeading() }
                    NavigationLink(value:ZoomRoute.row(park,offset:offset)) { ParkRow(night:night,closure:model.closure(park),week:model.nights(park,from:TonightScrub.evening(park,tonight:model.tonight(park),offset:offset),count:7)) }.buttonStyle(.plain).matchedTransitionSource(id:ZoomRoute.row(park).source,in:zoom).parkRowActions(park) { saveFailed=true }
                    // None after the last: the next section draws its own line.
                    if park.id != shown.last?.park.id { Divider().overlay(palette.rule) }
                }
            }
            // Only worth saying when a row actually reads "Estimate", in the rows' own words, as on Parks.
            if let note=UsualCloudsNote(Array(shown.dropFirst())) { Text(note.estimate).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
            // Under Differentiate Without Color the rows' week strips draw the best nights as stars, as on Parks.
            if access.differentiate && !typeSize.isAccessibilitySize { Text(NightMark.legend).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
        }
    }
    /// The sky over the starting point itself, for anyone not travelling tonight: the device's
    /// location only when Near me is already in use, else the chosen city or park. Not on first
    /// run, where the starting point is only an example. Not when the starting point is the park the
    /// answer already shows: its sky is that park's, one tap away, and would only be said twice.
    /// `darker`: the night "Darker on…" names under the dial, which the panel's own best night does not repeat.
    @ViewBuilder private func fromHome(hero:Park?,darker:Night?=nil)->some View {
        let here=location.latitude.flatMap { lat in location.longitude.map { (latitude:lat,longitude:$0) } }
        if model.startChosen, let origin=HomeSky.origin(location:here,place:model.homePlace,park:model.home), !FromHomePanel.repeats(origin,hero:hero) {
            FromHomePanel(origin:origin,now:model.today,lightsOut:lightsOut(origin,darker:darker))
        }
    }
    /// The darkest place in reach of a town or of where the person is (never of a park), when it is
    /// plainly darker, with its best night in the next `NightPlanner.horizon` nights.
    /// Its best night is left out when it is the very night "Darker on…" already names (`darker`).
    private func lightsOut(_ origin:HomeSky.Origin,darker:Night?=nil)->LightsOut.Target? {
        guard origin.source != .park else { return nil }
        let home=LightsOut.homeClass(latitude:origin.latitude,longitude:origin.longitude)
        guard let dark=LightsOut.darkest(candidates,latitude:origin.latitude,longitude:origin.longitude,homeClass:home.bortle) else { return nil }
        let nights=model.nights(dark.place,from:model.tonight(dark.place),count:NightPlanner.horizon)
        let best=NightPlanner.best(nights).flatMap { best in best.park.id==darker?.park.id && best.id==darker?.id ? nil : best }
        return LightsOut.Target(place:dark.place,meters:dark.meters,homeClass:home.bortle,homeKnown:home.known,best:best)
    }
    /// Forecasts older than they should be: offline; held back because the service asked Nyx to wait
    /// or this iPhone's request budget is spent, said as a refresh says it, in the answer's own time;
    /// or, online, answered with an error or nothing readable, said as a refresh says it.
    /// `-nyx-state held` and `-nyx-state unreachable` (DEBUG) show those lines.
    @ViewBuilder private func extras(hero:Park?)->some View {
        let stale=model.weatherEnabled && candidates.contains { model.staleForecasts.contains($0.id) }
        if DebugScenario.state=="error" || DebugScenario.state=="offline" || (stale && model.forecastAttempt == .offline) { Panel { Label("Offline calculations are ready. Refresh when a connection returns.",systemImage:"wifi.slash").font(.subheadline).foregroundStyle(palette.muted) } }
        else if (stale && model.forecastsHeldBack) || DebugScenario.state=="held" {
            let newest=model.parks.compactMap { model.forecasts[$0.id]?.updated }.max()
            Panel { Label(RefreshOutcome.paused(newest).line(in:hero?.timeZone ?? .current),systemImage:"pause.circle").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
        } else if stale || DebugScenario.state=="unreachable" {
            Panel { Label(RefreshOutcome.unreachable.line,systemImage:"clock.arrow.circlepath").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
        }
    }
    /// The night "Darker on…" shows under the dial: tonight's dial only, and only when no eclipse or
    /// shower takes that line (`nudge`).
    private func shownDarker(_ night:Night,offset:Int)->Night? {
        guard offset==0, case .none=upcoming(night.park) else { return nil }
        return darkerVerdict(than:night)
    }
    /// One quiet line under the hero, never more, the most significant first: a lunar eclipse the
    /// best park can see within the next three nights, then a major meteor shower's peak worth the
    /// trip (at least 20 an hour with the Moon down) at the best place in reach for it, then a clearly darker night ahead.
    /// `listed`: the parks with a row in "Other dark places" below, which say their own access and closure.
    @ViewBuilder private func nudge(park:Park,tonight:Night,listed:Set<String>)->some View {
        switch upcoming(park) {
        case .shower(let row):
            // The place the Shower page leads with, so the line never names another than the page it opens.
            capsule(text:row.sentence,spoken:row.spokenSentence,hint:ShowerRowLink.hint) { ShowerPage() } icon:{
                SkyGlyph(.meteors,color:palette.ink).frame(width:min(glyphSize,32),height:min(glyphSize,32))
            }
            // The dial shows another place, which leads there on its score: why the shower does not send them to it.
            if let why=model.showerInReach()?.plan.closureReason(park) {
                Text(why).font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).padding(.horizontal,12)
            }
            // Elsewhere than the answer above, and not in the list below: its access and any alert before the tap, as "Darker on…" says them.
            if row.id != park.id, !listed.contains(row.id) {
                if !row.park.drivable { AccessNoteLabel(park:row.park,alignment:.center).padding(.horizontal,12) }
                AccessLabels(lines:row.access(inList:false,unchecked:model.uncheckedNote(row.park)),centered:true).padding(.horizontal,12)
            }
        case .event(let event):
            capsule(text:event.text,hint:Text("Opens that night at the park.")) { ParkDetailView(park:park,initialDate:event.night.id) } icon:{
                SkyGlyph(SkyGlyph.Kind(event.glyph),color:palette.ink).frame(width:min(glyphSize,32),height:min(glyphSize,32))
            }
        case .waits: EmptyView()
        case .none: darkerAhead(than:tonight,listed:listed)
        }
    }
    /// Field mode, offered after sunset when this iPhone is already known to be in or near a park
    /// (location is never asked for just for this), or while a Stargazing Focus is on.
    @ViewBuilder private func fieldOffer(best:Park)->some View {
        if FieldPresenter.supported { fieldOfferButton(best:best) }
    }
    @ViewBuilder private func fieldOfferButton(best:Park)->some View {
        let now=model.present
        let here=location.latitude.flatMap { lat in location.longitude.flatMap { model.fieldPark(latitude:lat,longitude:$0) } }
        let focus=StargazingFocus.offersField() || DebugScenario.state=="stargazing"
        if let here, Self.isEvening(here,model.night(here),now:now) {
            fieldButton(park:here,text:String(localized:"You're at \(here.shortName). Start field mode"))
        } else if focus, Self.isEvening(best,model.night(best),now:now) || DebugScenario.state=="stargazing" {
            fieldButton(park:best,text:String(localized:"Stargazing Focus is on. Field mode at \(best.shortName)"))
        }
    }
    /// From sunset until the night is over.
    private static func isEvening(_ park:Park,_ night:Night,now:Date)->Bool {
        guard let sunset=night.sky.sunset else { return false }
        return now>=sunset && !FieldNight.isOver(night.sky,at:now)
    }
    private func fieldButton(park:Park,text:String)->some View {
        Button { FieldPresenter.present(park:park,model:model,in:commands) } label:{
            HStack(spacing:8) {
                Image(systemName:"scope").imageScale(.small).accessibilityHidden(true)
                Text(text).multilineTextAlignment(.leading)
                Image(systemName:"chevron.forward").imageScale(.small).font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
        }.buttonStyle(.capsuleAction).padding(.top,4)
        .accessibilityHint("Opens field mode: a dark red screen with tonight's milestones and where to look.")
    }
    private func upcomingEvent(_ park:Park)->TonightReach.Event? {
        TonightReach.upcomingEvent(park,nights:model.nights(park,from:model.tonight(park),count:TonightReach.eventNights)) { model.events($0) }
    }
    private func upcoming(_ park:Park)->TonightReach.Upcoming {
        TonightReach.upcoming(own:upcomingEvent(park),shower:model.showerInReach()?.plan,ready:model.showerInReach() != nil || aheadPrepared==TonightReach.key(aheadPool))
    }
    /// Tonight answers where; this answers when (`NightVerdict.darkerAhead`): the answer's own park's
    /// best night when it is clearly darker (its page's "Darker on…"), else Best nights' best night in
    /// reach, a closed park after the open ones; never one at a park that closes every night. Said with what it
    /// rests on ("77, usual clouds").
    @ViewBuilder private func darkerAhead(than tonight:Night,listed:Set<String>)->some View {
        if let ahead=darkerVerdict(than:tonight) { darkerCapsule(ahead,than:tonight,listed:listed) }
    }
    /// The night "Darker on…" names, nil until the pool's details are in (`aheadPrepared`) or when no
    /// night is clearly darker. Worked out once per set of inputs (`DarkerMemo`), so the From-home panel
    /// can ask which night it is without weighing the nights again.
    private func darkerVerdict(than tonight:Night)->Night? {
        let pool=aheadPool
        guard aheadPrepared == TonightReach.key(pool) else { return nil }
        // `dataRevision` moves with every forecast, detail and closure the verdict reads, so a kept verdict is never an old one.
        let key=DarkerMemo.Key(pool:TonightReach.key(pool),night:tonight.id,park:tonight.park.id,score:tonight.score.value,
                               revision:model.dataRevision,today:model.today,minute:Int(model.present.timeIntervalSince1970/60))
        return darkerMemo.verdict(for:key) {
            let closures=Dictionary(pool.compactMap { park in model.closure(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
            let here=model.nights(tonight.park,from:model.tonight(tonight.park),count:NightPlanner.horizon)
            return NightVerdict.darkerAhead(than:tonight,here:here,across:pool.map { model.nights($0,from:model.tonight($0),count:NightPlanner.horizon) },closures:closures)
        }
    }
    @ViewBuilder private func darkerCapsule(_ ahead:Night,than tonight:Night,listed:Set<String>)->some View {
        // Its access and closure are said once: under the dial at the answer's own park (`NightNotes`),
        // on its row when it is one of the other dark places below, else here, before the tap.
        let saysPlace=ahead.park.id != tonight.park.id && !listed.contains(ahead.park.id)
        capsule(text:NightVerdict.capsule(ahead,here:ahead.park.id==tonight.park.id),hint:Text("Opens that night at the park.")) {
            ParkDetailView(park:ahead.park,initialDate:ahead.id)
        } icon:{ Image(systemName:"moon.stars").imageScale(.small) }
        // A darker night somewhere the car cannot go says so before the tap, not after.
        if !ahead.park.drivable, saysPlace { AccessNoteLabel(park:ahead.park,alignment:.center).padding(.horizontal,12) }
        // Darker is the sky alone: a closure there, else its danger alert, is said beside it, never weighed into it.
        if saysPlace { AccessLabels(lines:AccessLine.lines(ahead.park,closure:model.closure(ahead.park),danger:model.danger(ahead.park)),centered:true).padding(.horizontal,12) }
    }
    private func capsule<Destination:View,Icon:View>(text:String,spoken:String?=nil,hint:Text,@ViewBuilder destination:@escaping ()->Destination,@ViewBuilder icon:()->Icon)->some View {
        let mark=icon()
        // A one-line capsule too wide for the column breaks at its dot, never mid-phrase, in a rounded
        // rectangle (a capsule's rim would cut two lines); VoiceOver still reads the one line.
        let broken=text.contains("\n") ? nil : text.range(of:" · ").map { text.replacingCharacters(in:$0,with:"\n") }
        return Group {
            if let broken {
                ViewThatFits(in:.horizontal) {
                    capsuleLink(Text(text),destination:destination,icon:mark).ownType()
                    capsuleLink(Text(broken).accessibilityLabel(text),rounded:true,destination:destination,icon:mark).ownType()
                }
            } else { capsuleLink(Text(text).accessibilityLabel(spoken ?? text),destination:destination,icon:mark).ownType() }
        }.padding(.top,4)
        .accessibilityHint(hint)
    }
    private func capsuleLink<Destination:View,Icon:View>(_ text:Text,rounded:Bool=false,destination:@escaping ()->Destination,icon:Icon)->some View {
        NavigationLink { destination() } label:{
            HStack(spacing:8) {
                icon.accessibilityHidden(true)
                text.multilineTextAlignment(.leading)
                Image(systemName:"chevron.forward").imageScale(.small).font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
        }.buttonStyle(CapsuleActionStyle(rounded:rounded))
    }
}
extension EnvironmentValues {
    /// The most a dial may measure across at accessibility sizes (`CelestialGauge`): Tonight holds
    /// it smaller, so the pill, the score and a closure under it all fit the first screen.
    @Entry var gaugeAccessibleMax: Double = .infinity
    /// The height a dial and its band word share at accessibility sizes (`CelestialGauge.accessibleSide(fitting:band:)`):
    /// Tonight on an iPhone in landscape, where both stand above the tab bar. Unbounded by default.
    @Entry var gaugeAccessibleHeight: Double = .infinity
}
/// Tonight's hero as measured on an iPhone in landscape (`TonightView.pillBeside`): its top in the page,
/// the heights of the context line and of the pill with its toggle, and a closure line's, each at the
/// hero's whole width, as they stand stacked.
private struct HeroFit: Equatable {
    var top=0.0, context=0.0, pill=0.0, closure=0.0
    /// Where the dial starts with the context and the pill stacked above it.
    var stackedTop: Double { top+context+TonightView.heroSpacing+pill+TonightView.heroSpacing }
}
/// Tonight's hero beside the dial on an iPhone in landscape: the views with a `Row` stack down the leading
/// half in that order, `spacing` apart and each centred; the one without (the dial) stands in the trailing
/// half; both from the top, `gap` apart. A `twin` row takes the column's width and no room.
nonisolated private struct BesideDial: Layout {
    struct Row: LayoutValueKey { static let defaultValue: Int?=nil }
    /// Hidden twins, measured at the column's width.
    static let twin=Int.max
    /// Either side of the dial's ring (`StepsBeside.flank`): laid over the dial's column from its top, the ring's height (`ring`).
    static let flank = -1
    var spacing: Double
    var gap: Double
    var ring=0.0
    private func column(_ subviews:Subviews)->[LayoutSubview] {
        subviews.filter { $0[Row.self].map { $0>=0 && $0 != Self.twin } ?? false }.sorted { ($0[Row.self] ?? 0)<($1[Row.self] ?? 0) }
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        let width=proposal.width ?? 0, half=ProposedViewSize(width:max(0,(width-gap)/2),height:nil)
        let left=column(subviews).map { $0.sizeThatFits(half).height }
        let right=subviews.filter { $0[Row.self] == nil }.map { $0.sizeThatFits(half).height }.max() ?? 0
        return CGSize(width:width,height:max(left.reduce(0,+)+spacing*Double(max(0,left.count-1)),right))
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let side=max(0,(bounds.width-gap)/2), half=ProposedViewSize(width:side,height:nil)
        var y=bounds.minY
        for view in column(subviews) {
            view.place(at:CGPoint(x:bounds.minX+side/2,y:y),anchor:.top,proposal:half)
            y+=view.sizeThatFits(half).height+spacing
        }
        for view in subviews where view[Row.self] == nil || view[Row.self] == Self.twin {
            let twin=view[Row.self] != nil
            view.place(at:CGPoint(x:bounds.minX+(twin ? side/2 : side+gap+side/2),y:bounds.minY),anchor:.top,proposal:half)
        }
        for view in subviews where view[Row.self] == Self.flank {
            view.place(at:CGPoint(x:bounds.minX+side+gap,y:bounds.minY),anchor:.topLeading,proposal:ProposedViewSize(width:side,height:ring))
        }
    }
}
/// Tonight's column beside the dial on an iPhone in landscape (`TonightView.stepsBeside`): the pill with
/// its toggle and any closure as they stand there, and at that width the context, its night alone, and each
/// way of setting the steps and the way back.
private struct BesideFit: Equatable {
    var pill=0.0, closure=0.0, context=0.0, day=0.0, apart=0.0, glyphs=0.0
    /// The dial's column width, and its ring's side at accessibility sizes (0 otherwise).
    var side=0.0, ring=0.0
}
/// Tonight's answer and the moment "tonight" is judged from: either changing hands the pick on.
private struct TonightPickKey: Equatable {
    let id: String?
    let night: Date
}
/// The quiet facts under Tonight's dial when nothing is closed: "No closures listed · check alerts
/// before you go · forecast from Oct 8, 1:51 PM" on one line when it fits, wrapped at a dot when it
/// does not, and one fact per line, each a sentence, at accessibility sizes.
struct CaveatLine: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let facts:[String]
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize || facts.count<2 { stacked }
            else {
                ViewThatFits(in:.horizontal) {
                    line(facts)
                    VStack(spacing:2) { line(Array(facts.dropLast())); line([Self.sentence(facts[facts.count-1])]) }
                    stacked
                }
            }
        }
        .font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.center)
    }
    /// Each line speaks its facts as sentences, without the dots. (Not one ignoring container over the
    /// `ViewThatFits`: the accessibility audit then finds the unused layouts as empty, too-small nodes.)
    private func line(_ parts:[String])->some View {
        Text(parts.joined(separator:" · ")).lineLimit(1).accessibilityLabel(Phrase.sentences(parts.map(Self.sentence)))
    }
    private var stacked: some View {
        VStack(spacing:2) { ForEach(Array(facts.enumerated()),id:\.offset) { _,fact in Text(Self.sentence(fact)).fixedSize(horizontal:false,vertical:true) } }
    }
    /// A fact that starts a line starts with a capital, in either language.
    static func sentence(_ fact:String)->String { fact.prefix(1).uppercased(with:.current)+fact.dropFirst() }
}

/// Why Nyx is about to ask iOS for something, before iOS asks: the reason, one button that goes on to the
/// question, and the sheet's close button as the one way out, over the stars as every sheet is.
struct PermissionExplainer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol:String
    let title:LocalizedStringKey
    let message:LocalizedStringKey
    let action:LocalizedStringKey
    let proceed:()->Void
    var body: some View {
        NavigationStack {
            ScrollView {
                CalmState(symbol:symbol,title:title,message:message).padding(.horizontal,NyxMetrics.pagePadding)
                // At accessibility sizes the button follows the reason down the page: pinned, the way on took
                // most of the screen and covered the reason (on an iPhone SE all but the title).
                if typeSize.isAccessibilitySize { choice.padding(.bottom,24) }
            }.defaultScrollAnchor(DebugScenario.isEnabled("bottom") ? .bottom : .top).background(NightBackground(veil:0.5))
            // Otherwise the choice stays pinned under the message, so the sheet never shows only Close.
            .safeAreaInset(edge:.bottom) { if !typeSize.isAccessibilitySize { choice.background { LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black.opacity(0.85),location:0.25)],startPoint:.top,endPoint:.bottom).ignoresSafeArea(edges:.bottom).accessibilityHidden(true) } } }
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(role:.close) { dismiss() } } }.singleControlBar() }
            // Three quarters, not half: on an iPhone SE half the screen held the pinned button and only the
            // title above it, so the reason was out of sight. The whole screen at accessibility sizes.
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.fraction(0.75),.large])
            // A form-sized card on iPad, never a page stretched across the window.
            .presentationSizing(.form)
    }
    private var choice: some View {
        // The label wraps rather than truncating ("Use my loca…" at AX5).
        Button(action:proceed) { Text(action).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true) }.secondaryAction()
            .padding(.horizontal,NyxMetrics.pagePadding).padding(.vertical,12).frame(maxWidth:.infinity)
    }
}
#Preview("Explainer") { PermissionExplainer(symbol:"location",title:"Find dark places near you",message:"Nyx compares distances on this iPhone. Your location is never sent to a service.",action:"Use my location") {}.preferredColorScheme(.dark) }
#Preview("Explainer • AX5") { PermissionExplainer(symbol:"location",title:"Find dark places near you",message:"Nyx compares distances on this iPhone. Your location is never sent to a service.",action:"Use my location") {}.dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Tonight") { NavigationStack { TonightView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Tonight • from abroad") { NavigationStack { TonightView() }.environment(TonightReach.previewModel(from:"Reykjavík")).preferredColorScheme(.dark) }
#Preview("Tonight • from abroad, AX5, night vision") {
    NavigationStack { TonightView() }.environment(TonightReach.previewModel(from:"Paris")).dynamicTypeSize(.accessibility5)
        .environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("Tonight • from abroad, wide iPad") { NavigationStack { TonightView() }.environment(TonightReach.previewModel(from:"Sydney")).frame(width:1180,height:820).preferredColorScheme(.dark) }
#Preview("Caveat • two facts") { CaveatLine(facts:[String(localized:"No closures listed"),String(localized:"check alerts before you go")]).padding(24).frame(width:402).background(.black).preferredColorScheme(.dark) }
#Preview("Caveat • no alerts listed") { CaveatLine(facts:[String(localized:"No alerts listed"),String(localized:"confirm access before you go")]).padding(24).frame(width:402).background(.black).preferredColorScheme(.dark) }
#Preview("Caveat • old forecast, wraps at the last dot") { CaveatLine(facts:[String(localized:"No closures listed"),String(localized:"check alerts before you go"),"forecast from Oct 8, 1:51 PM"]).padding(24).frame(width:402).background(.black).preferredColorScheme(.dark) }
#Preview("Caveat • old forecast, AX5") { CaveatLine(facts:[String(localized:"No closures listed"),String(localized:"check alerts before you go"),"forecast from Oct 8, 1:51 PM"]).padding(24).frame(width:402).background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Caveat • night vision") { CaveatLine(facts:[String(localized:"No closures listed"),String(localized:"check alerts before you go"),"forecast from Oct 8, 1:51 PM"]).padding(24).frame(width:402).background(.black).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark) }
/// Which places Tonight weighs, apart from the view so it can be tested.
nonisolated enum TonightReach {
    typealias Event=(night:Night,glyph:WhatsUp.Events.Glyph,text:String)
    /// The eclipse or shower Tonight offers at its answer's own park, from `nights` (tonight's first). None at a park
    /// that closes to the public every night, as the reminders: Nyx recommends no night there unasked.
    static func upcomingEvent(_ park:Park,nights:[Night],events:(Night)->WhatsUp.Events)->Event? {
        guard !park.closesAtNight else { return nil }
        func when(_ night:Night)->String { night.id==nights.first?.id ? String(localized:"tonight") : String(localized:"on \(park.dayLabel(night.id))") }
        for night in nights {
            if let eclipse=events(night).eclipse, let visible=eclipse.visible {
                return (night,.eclipse,String(localized:"\(WhatsUp.eclipseName(eclipse.eclipse)) \(when(night)) at \(park.shortName), \(park.time(visible.start))"))
            }
        }
        for night in nights {
            if let shower=events(night).reminderShower {
                return (night,.meteors,String(localized:"\(shower.shower.localizedName) peak \(when(night)): \(WhatsUp.rateText(shower.hourlyRate)) at \(park.shortName)"))
            }
        }
        return nil
    }
    /// Which line stands under Tonight's dial about an event ahead.
    enum Upcoming {
        /// The next shower's best place in reach, on its own page.
        case shower(ShowerPlan.Row)
        /// An eclipse, or a shower at the answer's own park, on that park's page.
        case event(Event)
        /// A shower peaks at the answer's own park, and whether a better place is in reach is still being worked out.
        case waits
        case none
    }
    /// Tonight looks this many nights ahead, tonight's included.
    static let eventNights=4
    /// An eclipse at the answer's own park first, being rare. Then the shower: the place the planner recommends, where that
    /// night earns a line (`Row.earnsReminder`) and is near enough. Never the answer's own park against it: Plan and Siri would
    /// name another place or night. The park's own peak stands only where there is no plan at all.
    static func upcoming(own:Event?,shower plan:ShowerPlan?,ready:Bool)->Upcoming {
        if let own, own.glyph == .eclipse { return .event(own) }
        guard ready else { return own == nil ? .none : .waits }
        if let row=plan?.recommended, row.earnsReminder, let now=plan?.now, row.night.id<=row.park.date(row.park.currentNight(at:now),addingDays:eventNights-1) { return .shower(row) }
        return plan == nil ? own.map(Upcoming.event) ?? .none : .none
    }
    /// Beyond this many places in reach, the first ranking is of a shortlist until every night is ready.
    static let shortlistSize=40
    /// Abroad, the coming nights are looked at for this many of the best places tonight.
    static let aheadSize=12
    /// From a US starting point with only US places in range: the national parks, exactly as before
    /// the world catalogue (US dark-sky places and saved spots stay out of Tonight there, as they did).
    /// From anywhere else, near a border, or where no national park in reach is open at night: every place in
    /// range, curated, catalogue and saved spots alike, ranked as the parks always were (a park that closes
    /// every night last).
    static func candidates(parks:[Park],places:[Park],originInUS:Bool)->[Park] {
        if originInUS, parks.contains(where:{ !$0.closesAtNight }), places.allSatisfy({ $0.countryCode.uppercased()=="US" }) { return parks }
        return places
    }
    /// Whether the answer is the first choice but not the darkest: a park in reach (on the map, in view) that closes
    /// every night scores higher that night. The same on every width, whether or not the page lists that park.
    static func outscoredByClosingPark(_ answer:(score:Int,closesAtNight:Bool),places:[(score:Int,closesAtNight:Bool)])->Bool {
        !answer.closesAtNight && places.contains { $0.closesAtNight && $0.score>answer.score }
    }
    /// Whether a circle of `radiusMeters` around a point leaves the US outline (`USOutline`): sampled at
    /// 36 bearings on rings at a third, two thirds and all of the radius. A coast counts as an edge.
    static func crossesUSEdge(latitude:Double,longitude:Double,radiusMeters:Double)->Bool {
        let earth=Park.earthRadius, lat=latitude * .pi/180, lon=longitude * .pi/180
        for ring in [1.0/3,2.0/3,1] {
            let d=radiusMeters*ring/earth
            for step in 0..<36 {
                let bearing=Double(step)*10 * .pi/180
                let lat2=asin(sin(lat)*cos(d)+cos(lat)*sin(d)*cos(bearing))
                let lon2=lon+atan2(sin(bearing)*sin(d)*cos(lat),cos(d)-sin(lat)*sin(lat2))
                var east=lon2*180 / .pi
                if east>180 { east-=360 } else if east < -180 { east+=360 }
                if !USOutline.contains(latitude:lat2*180 / .pi,longitude:east) { return true }
            }
        }
        return false
    }
    /// At most `limit` places to rank first: every curated park and saved spot in reach, then catalogue
    /// places by what their sky offers before any forecast (the lower Bortle class first, a DarkSky
    /// designation next), then the nearer. Only an order of work: the answer is still the best score.
    static func shortlist(_ places:[Park],latitude:Double,longitude:Double,limit:Int=shortlistSize)->[Park] {
        let kept=places.filter { !$0.isCatalogPlace }
        let rest=places.filter(\.isCatalogPlace).map { ($0,$0.distanceMeters(latitude:latitude,longitude:longitude)) }.sorted { a,b in
            if a.0.bortleEstimate != b.0.bortleEstimate { return a.0.bortleEstimate<b.0.bortleEstimate }
            if a.0.darkSkyDesignated != b.0.darkSkyDesignated { return a.0.darkSkyDesignated }
            return (a.1,a.0.id)<(b.1,b.0.id)
        }.map(\.0)
        return Array((kept+rest).prefix(max(limit,kept.count)))
    }
    /// The same places in reach, the same key: whether their nights have been worked out.
    static func key(_ places:[Park])->String { places.map(\.id).sorted().joined(separator:",") }
    /// The same, on one night (`PlanModel.today`): what a page prepares the reach for, again once the night turns over.
    static func key(_ places:[Park],night:Date)->String { key(places)+"@\(Int(night.timeIntervalSince1970))" }
    /// Whether Tonight's answer waits for tonight at every place in reach (`prepared`, their `key`): only
    /// where more are in reach than the shortlist holds (abroad), so the leader a shortlist names is never
    /// replaced a moment later by a place beyond it, under clearer skies.
    static func waits(_ places:[Park],prepared:String?)->Bool { places.count>shortlistSize && prepared != key(places) }
    /// What Tonight ranks: every place in reach unless it waits (`waits`), and then the last set it ranked
    /// whole (`kept`, for an earlier radius or location) while the place it named (`leader`) is still in
    /// reach, so the answer on screen stays until the new one is ready; otherwise nil, the loader. Never a
    /// shortlist's leader, nor a place the new reach has left behind.
    static func pool(_ places:[Park],prepared:String?,kept:[Park]?=nil,leader:String?=nil)->[Park]? {
        guard waits(places,prepared:prepared) else { return places }
        guard let kept, let leader, places.contains(where:{ $0.id==leader }) else { return nil }
        return kept
    }
    /// For previews: a model starting from a city abroad, with the catalogue on its way.
    @MainActor static func previewModel(from city:String)->PlanModel {
        let model=PlanModel()
        model.prepareCatalog()
        if let place=StartingPlaces.all.first(where:{ $0.name==city }) { model.choose(place) }
        return model
    }
}
/// The nights Tonight has already marked with the double tap, so each is felt once.
enum FoundNights {
    private static let key="foundNights"
    static func felt(_ night:String,defaults:UserDefaults = .standard)->Bool { (defaults.stringArray(forKey:key) ?? []).contains(night) }
    /// Keeps the last 20, which covers every park in reach for weeks of nights.
    static func note(_ night:String,defaults:UserDefaults = .standard) {
        let list=(defaults.stringArray(forKey:key) ?? []).filter { $0 != night }+[night]
        defaults.set(Array(list.suffix(20)),forKey:key)
    }
}
/// The night chosen on Tonight's river (wide windows), with the park it was chosen at.
struct RiverChoice: Equatable {
    let parkID: String
    let night: Date
    /// The night, when it was chosen at this park; nil at any other.
    func night(at park: Park) -> Date? { parkID==park.id ? night : nil }
}
/// Tonight's dial stepped through the coming nights, apart from the view so it can be tested. Each
/// step is a night after tonight, counted in each place's own time zone, so "Friday" is Friday night
/// wherever the place is; the dial shows the darkest place in reach that night.
nonisolated enum TonightScrub {
    /// Tonight and the next 13 nights: two weeks, the reach of the cloud forecast and its early look,
    /// and the nights "where is darkest" can still be planned around. Every later night is Plan's.
    static let nights=14
    static var last:Int { nights-1 }
    /// Points of sideways drag per night: two weeks in about one sweep of a thumb across the dial.
    static let pitch=24.0
    static func clamp(_ offset:Int)->Int { min(last,max(0,offset)) }
    /// The river's rule, so both read a drag alike: mostly sideways scrubs, anything else scrolls the page.
    static func isHorizontal(_ translation:CGSize)->Bool { abs(translation.width)>abs(translation.height) }
    /// The night a drag reaches from the night it began on: a night per `pitch` points (from half a pitch,
    /// so the first step comes early), later toward the leading edge (left, or right in a right-to-left
    /// language), held to tonight and the last night.
    static func offset(from start:Int,translation:Double,rightToLeft:Bool=false,pitch:Double=pitch)->Int {
        let steps=Int((translation/pitch).rounded())
        return clamp(start+(rightToLeft ? steps : -steps))
    }
    /// The date `offset` nights after a place's tonight, as `PlanModel.nights(_:from:count:)` steps it.
    static func evening(_ park:Park,tonight:Date,offset:Int)->Date { offset==0 ? tonight : park.date(tonight,addingDays:offset) }
    /// The dial's value for VoiceOver: "Fri, Oct 30: Joshua Tree, 82, Excellent", the score with what it
    /// rests on beyond the forecast ("82, usual clouds", `NightVerdict.scored`); "Tonight: …" tonight.
    static func spokenValue(_ night:Night,tonight:Bool)->String {
        let day=tonight ? String(localized:"Tonight") : night.park.dayLabel(night.id)
        return String(localized:"\(day): \(night.park.shortName), \(NightVerdict.scored(night)), \(night.score.band.label)")
    }
}
/// The dial's sideways drag, as a UIKit pan that begins only when the finger moves more across than
/// up or down. A SwiftUI drag on the dial, even a simultaneous one, kept a swipe that began on it from
/// scrolling the page (seen on an iPhone SE, where the dial is a third of the first screen).
/// `changed` gets the translation in the window while dragging, and nil when the drag ends or is cancelled.
private struct DialPan: UIGestureRecognizerRepresentable {
    var enabled=true
    let changed:(CGSize?)->Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer:UIGestureRecognizer)->Bool {
            guard let pan=recognizer as? UIPanGestureRecognizer else { return true }
            let velocity=pan.velocity(in:pan.view)
            return TonightScrub.isHorizontal(CGSize(width:velocity.x,height:velocity.y))
        }
    }
    func makeCoordinator(converter:CoordinateSpaceConverter)->Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context:Context)->UIPanGestureRecognizer {
        let recognizer=UIPanGestureRecognizer()
        recognizer.delegate=context.coordinator
        recognizer.isEnabled=enabled
        return recognizer
    }
    func updateUIGestureRecognizer(_ recognizer:UIPanGestureRecognizer,context:Context) { recognizer.isEnabled=enabled }
    func handleUIGestureRecognizerAction(_ recognizer:UIPanGestureRecognizer,context:Context) {
        switch recognizer.state {
        case .began,.changed: let moved=recognizer.translation(in:nil); changed(CGSize(width:moved.x,height:moved.y))
        default: changed(nil)
        }
    }
}
/// Tonight's dial steps through the nights, which nothing on it shows: said once, and closed by the first step.
struct DialNightsTip: Tip {
    /// One donation per launch. The first launch is for the answer itself (the tip would sit over the
    /// place the score is for), so the dial's hidden gesture is offered from the second launch on.
    static let launched=Tips.Event(id:"nyx.launched")
    var rules: [Rule] { #Rule(Self.launched) { $0.donations.count >= 2 } }
    var title: Text { Text("Drag across the dial") }
    var message: Text? { Text("Step through the next two weeks. Each night shows its first choice in reach.") }
    var image: Image? { Image(systemName:"hand.draw") }
}
/// Tonight's "Darker on…" verdict, kept until one of its inputs moves: reading 30 nights at every place
/// in reach took about 2 ms, and the page redraws on every step of the dial. A plain reference held in
/// `@State`, so keeping it never redraws the page.
@MainActor final class DarkerMemo {
    struct Key: Equatable { let pool: String; let night: Date; let park: String; let score: Int; let revision: Int; let today: Date; let minute: Int }
    private var kept: (key: Key, verdict: Night?)?
    func verdict(for key: Key, _ work: () -> Night?) -> Night? {
        if let kept, kept.key == key { return kept.verdict }
        let verdict=work()
        kept=(key, verdict)
        return verdict
    }
}
