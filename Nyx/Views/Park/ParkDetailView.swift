import SwiftUI
import SwiftData

/// A park's page in three chapters on one scroll: **The night** (the score with any closure beside
/// it, the best window, the river and what to check before you go), **The sky** (the real sky,
/// the shape of the night, what's up, the Moon at size, clouds and air) and **The place** (sky
/// glow, spots, ranger programs, what protects this sky, the park in the Park Service's words).
/// A pinned segmented index jumps between them and follows the scroll; at accessibility sizes,
/// where segments cannot grow with the text, a "Jump to" menu in the bar does the same, and the
/// chapter headings carry the page (they are VoiceOver headings throughout).
enum ParkChapter: String, CaseIterable, Identifiable, Hashable {
    case tonight, sky, place
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        // Not "Tonight": the river below it moves to other nights, and on iPad the tab above it has that name,
        // so Voice Control heard one name for two controls.
        case .tonight: "The night"
        case .sky: "The sky"
        case .place: "The place"
        }
    }
    /// The chapter in view: the last whose top has reached the reading line under the index.
    static func current(tops:[ParkChapter:CGFloat],line:CGFloat)->ParkChapter {
        allCases.last { (tops[$0] ?? .infinity)<=line } ?? .tonight
    }
}
struct ParkDetailView: View {
    @Environment(PlanModel.self) var model
    @Environment(\.nyx) var palette
    @Environment(\.modelContext) private var context
    @MotionReduced var reduceMotion: Bool
    @Environment(\.dynamicTypeSize) var typeSize
    @Environment(\.nyxAccess) private var access
    /// The root's hold on an unseen score reveal (onboarding, first light), passed on to the hero.
    @Environment(\.nyxRevealHeld) private var revealHeld
    /// The page has finished arriving (the zoom or the sheet), so the score's first count plays on a
    /// still page rather than under the transition. At once under Reduce Motion and Cross-Fade.
    @State private var arrived=false
    /// The hero's own hold: the root's, the page still arriving, or (a page opened in the first
    /// moments of a slow launch) the offline caches still being read, whose forecast would change the score.
    var heroHeld:Bool { revealHeld || !arrived || model.cachesPending }
    @Query private var saved:[SavedPark]
    /// The place the page was opened with. A saved spot is read again from the model (`park`), so a
    /// rename shows at once; once deleted, the page keeps what it opened with until it closes.
    private let given:Park
    var park:Park { given.isSavedSpot ? (model.park(given.id) ?? given) : given }
    var initialDate:Date?=nil
    /// Opened from a link to that night's What's up (`nyx://whatsup`): scroll there once.
    var focusWhatsUp=false
    /// Told whenever the night on show changes, so a park's own window can keep it (`ParkWindowRoot`).
    var nightChanged:((Date)->Void)?=nil
    init(park:Park,initialDate:Date?=nil,focusWhatsUp:Bool=false,nightChanged:((Date)->Void)?=nil) {
        given=park; _selected=State(initialValue:nil); self.initialDate=initialDate; self.focusWhatsUp=focusWhatsUp; self.nightChanged=nightChanged
    }
    @State var selected:Date?
    @State private var breakdown=false
    /// The breakdown beside the page in a wide window (`WideLayout.inspector`); a sheet otherwise.
    @State private var inspector=false
    @Environment(\.horizontalSizeClass) var sizeClass
    @Environment(\.verticalSizeClass) var verticalSize
    @Environment(\.supportsMultipleWindows) private var multipleWindows
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @State private var persistenceError=false
    /// Saved or removed, and stored: felt as one tick, as from a row's menu (`parkRowActions`).
    @State private var saveChanges=0
    @State private var scrubbing=false
    /// The night the sky behind the page and the sky chapter keep while the river is scrubbed: the
    /// last one the finger rested on. Nil otherwise, when they follow the river's night. Released
    /// (with a cross-fade on the shared spring) when the finger lifts (`TimeRiver.hold`).
    @State var heldNight:Date?
    /// A finger holds the sky arc: the page holds still, the Moon keeps its relief.
    @State private var holdingArc=false
    @State private var width=0.0
    @State private var chapter=ParkChapter.tonight
    /// A chapter chosen in the bar's "Jump to" menu, scrolled to by the page (`jumpMenu`).
    @State private var jump:ParkChapter?
    /// Chapter positions, kept out of observation so scrolling never re-evaluates the page.
    @State private var tracker=ChapterTracker()
    @State var titleGone=false
    /// The score's readout has been scrolled fully into view (its tip waits for it).
    @State var readoutSeen=false
    @State var showsSky=DebugScenario.isEnabled("sky-view")
    /// What's up has been scrolled to for a link that asked for it (`focusWhatsUp`).
    @State private var focusedWhatsUp=false
    var night:Night { model.night(park,on:selected ?? openedNight ?? model.tonight(park)) }
    /// The night the page was opened on while it is still ahead: one that has passed (the page left
    /// open past sunrise) gives way to tonight, as a restored window and Handoff do (`LaunchPark.night`).
    var openedNight:Date? { Self.openedNight(initialDate,in:park,tonight:model.tonight(park)) }
    static func openedNight(_ date:Date?,in park:Park,tonight:Date)->Date? {
        date.flatMap { LaunchPark.night(park.evening($0),tonight:tonight,whatsUp:false)?.date }
    }
    /// The night the sky chapter and the background show: the river's, except while it is scrubbed,
    /// when they hold the night the scrub began on and change once, on release.
    var skyNight:Night { heldNight.map { model.night(park,on:$0) } ?? night }
    var isTonight:Bool { night.id==model.tonight(park) }
    private var isSaved:Bool { saved.contains{$0.parkID==park.id} }
    var outlook:NightOutlook? { model.outlook(night) }
    /// The river covers tonight and the next 29 nights, or starts at a night chosen outside that span.
    var riverStart:Date {
        let tonight=model.tonight(park)
        guard let chosen=openedNight else { return tonight }
        return chosen>=tonight && chosen<park.date(tonight,addingDays:NightPlanner.horizon) ? tonight : chosen
    }
    /// Two columns on a wide iPad: tonight (gauge, river, access) stays in view on the left while
    /// the sky and the place scroll on the right. One readable column otherwise.
    private var wide:Bool { WideLayout.columns(width:width,largeText:typeSize.isAccessibilitySize)==2 }
    /// iPhone Duo's fold on its inner display, half open or flat (`readingFold`); nil everywhere else.
    @State private var fold:Fold?
    /// The pinned index: one column, standard text sizes (segments do not grow with the text).
    private var showsIndex:Bool { !wide && !typeSize.isAccessibilitySize }
    /// The index as a menu in the bar instead: one column at accessibility sizes.
    private var showsJumpMenu:Bool { !wide && typeSize.isAccessibilitySize }
    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if wide {
                    // Both columns within a readable width, centred in a very wide window: the room
                    // beyond it is each scroll view's own margin, so both still scroll from the window's edges.
                    let side=WideLayout.twoColumnSide(width)
                    // iPhone Duo's inner display: tonight on one side of the fold, the sky and the
                    // place on the other, each column's own padding keeping its words off the crease.
                    let folded=fold.flatMap { f in f.leadingWidth(in:width).map { (leading:$0,gap:f.width) } }
                    // Half the shared column gap at each inner edge, so the columns stand as far apart as every
                    // other wide page's; across a fold each keeps its full padding off the crease.
                    let inner=folded == nil ? NyxMetrics.columnGap/2 : 24
                    HStack(alignment:.top,spacing:folded?.gap ?? 0) {
                        ScrollView { VStack(spacing:26) { tonightChapter(proxy).ownType() }.padding([.vertical,.leading],NyxMetrics.pagePadding).padding(.trailing,inner) }
                            .contentMargins(.leading,side,for:.scrollContent)
                            .scrollDisabled(scrubbing || holdingArc).restsDecorationWhileScrolling().frame(width:folded?.leading ?? WideLayout.leadingWidth(width)+side)
                        // The sky arc lives here, so its held finger holds this column still too.
                        ScrollView { VStack(spacing:26) { skyChapter.ownType(); placeChapter.ownType() }.padding([.vertical,.trailing],NyxMetrics.pagePadding).padding(.leading,inner) }
                            .contentMargins(.trailing,side,for:.scrollContent)
                            .scrollDisabled(scrubbing || holdingArc).restsDecorationWhileScrolling()
                    }
                } else {
                    ScrollView {
                        VStack(spacing:26) {
                            tonightChapter(proxy).ownType().modifier(ChapterTop(chapter:.tonight,report:report))
                            skyChapter.ownType().modifier(ChapterTop(chapter:.sky,report:report))
                            placeChapter.ownType().modifier(ChapterTop(chapter:.place,report:report))
                        }
                        // Under the pinned index the page's own top margin is half, so the score sits higher.
                        .padding(.horizontal,NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).padding(.top,showsIndex ? 12 : NyxMetrics.pagePadding).readableColumn()
                    }
                    .scrollDisabled(scrubbing || holdingArc).restsDecorationWhileScrolling()
                    .safeAreaBar(edge:.top) { if showsIndex { index(proxy) } }
                }
            }
            // The bar's "Jump to" menu asks for a chapter (`toolbar`); the scroll happens here, where the reader is.
            .onChange(of:jump) { _,target in
                guard let target else { return }
                jump=nil
                withAnimation(reduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo(target,anchor:.top) }
            }
            .onPreferenceChange(RiverScrubbingKey.self) { now in
                scrubbing=now
                // The river releases its hold when the finger lifts; a scrub cut short by the system releases it here.
                if !now, heldNight != nil { withAnimation(reduceMotion ? nil : NyxMotion.spring) { heldNight=nil } }
            }
            .onPreferenceChange(ArcHoldingKey.self) { holdingArc=$0 }
            // The Moon hero drops its relief while the river or the Moon is scrubbed.
            .environment(\.moonRelief,!scrubbing)
            .task {
                // DEBUG store capture (`-nyx-listen`): the shape of the night at the top.
                if DebugScenario.isEnabled("listen") {
                    try? await Task.sleep(for:.milliseconds(500))
                    proxy.scrollTo("sky",anchor:.top); return
                }
                #if DEBUG
                // DEBUG captures: `-nyx-chapter sky|place|moon|spots|programs` opens at that part of the page.
                // The page grows above the target as What's up and its alarm rows arrive, so the scroll is
                // repeated until that has settled (about 3 s); the Moon is centred, every other part at the top.
                if let target=ProcessInfo.processInfo.arguments.firstIndex(of:"-nyx-chapter").flatMap({ ProcessInfo.processInfo.arguments.dropFirst($0+1).first }) {
                    let id=ParkChapter(rawValue:target).map { AnyHashable($0) } ?? AnyHashable(target)
                    let anchor:UnitPoint=target=="moon" ? .center : .top
                    try? await Task.sleep(for:.milliseconds(700))
                    for _ in 0..<10 {
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo(id,anchor:anchor)
                        try? await Task.sleep(for:.milliseconds(250))
                    }
                    return
                }
                // DEBUG promo capture (`-nyx-demo-river`): the river in view, then a slow scrub along its
                // thirty nights and back to the best one, as a finger would drag it. Never in Release.
                if DebugScenario.isEnabled("demo-river") {
                    try? await Task.sleep(for:.milliseconds(600))
                    proxy.scrollTo("river",anchor:.center)
                    try? await Task.sleep(for:.seconds(2.5))
                    let nights=model.nights(park,from:riverStart,count:NightPlanner.horizon)
                    for night in nights { guard !Task.isCancelled else { return }; selected=night.id; try? await Task.sleep(for:.milliseconds(110)) }
                    let best=NightPlanner.best(Array(nights.prefix(20)))
                    for night in nights.reversed() where night.id >= (best?.id ?? night.id) { guard !Task.isCancelled else { return }; selected=night.id; try? await Task.sleep(for:.milliseconds(70)) }
                    return
                }
                #endif
                // Once per page: coming back from a pushed page keeps the reader where they were.
                guard focusWhatsUp, !focusedWhatsUp else { return }
                // After the zoom or sheet settles, so the scroll reads as arriving rather than jumping.
                try? await Task.sleep(for:.milliseconds(500))
                guard !Task.isCancelled else { return }
                focusedWhatsUp=true
                withAnimation(reduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo("whatsup",anchor:.top) }
            }
        }
        // The page keeps its type to itself, as its chapters do: together they ran a test build out of stack.
        .ownType()
        // A page opened in the first moments of a slow launch (a link, a restored window) waits for
        // the offline caches with the loader over its own sky, never a score they would change.
        .scoreGate(background:false)
        .measuringWidth($width)
        // The fold of iPhone Duo's inner display, in the page's coordinates; the columns ease to it.
        .readingFold($fold)
        .animation(reduceMotion ? nil : NyxMotion.spring,value:fold)
        // iPad keyboard: ⌘← and ⌘→ move along the river, as dragging it does.
        .nightKeys { delta in step(delta) }
        // Left open past sunrise, the river moves on to the new tonight; a chosen night that has
        // dropped off it is released, so the gauge and the river always show the same night.
        .onChange(of:riverStart) { _,start in
            if let chosen=selected, chosen<start || chosen>=park.date(start,addingDays:NightPlanner.horizon) { selected=nil }
        }
        .onAppear { KeepThisNight.container=context.container }
        // Handoff to another device, and the park Siri sees on screen.
        .parkHandoff(park,night:night.id)
        .defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) } ?? (DebugScenario.isEnabled("bottom") ? .bottom : .top)).background(NightBackground(seed:park.id,score:skyNight.score.value,park:park,night:skyNight.id))
            // Under the full-screen sky the page's own stars and dial rest, so the turning sky has the frames.
            .environment(\.skyResting,showsSky)
            .navigationTitle(park.shortName).navigationBarTitleDisplayMode(.inline)
            .modifier(SkyFullBleed(enabled:!wide))
            .sheet(isPresented:$breakdown) { NavigationStack { ScoreBreakdownView(night:night,isTonight:isTonight) }.nyxPresentation().presentationDetents([.large]) }
            // Wide iPad: the breakdown stays beside the page and follows the river's night. It closes from the
            // page's own bar (`toolbar`): in the Parks split view with the list hidden, the only place a 13-inch
            // iPad has room for it there, the inspector's own bar items were dropped.
            .inspector(isPresented:$inspector) { NightInspector(night:night,isTonight:isTonight) }
            .nightBehindBars()
            // The page's bar items below the inspector, not above it: declared inside, in the Parks split view
            // they went to the inspector's column and the park's bar stood empty (no Save, Share or Jump to).
            .toolbar { toolbar }
            .onChange(of:width) { _,_ in if inspector, !inspectorRoom { inspector=false } }
            .onChange(of:sizeClass) { _,_ in if inspector, !inspectorRoom { inspector=false } }
            // Only a night chosen here is kept: storing the one the page opened on would hold a
            // restored window on that date after it has passed.
            .onChange(of:night.id) { _,id in nightChanged?(id) }
            // DEBUG captures (`-nyx-inspector`): the breakdown open beside the page where it has room.
            .task { if DebugScenario.isEnabled("inspector") { try? await Task.sleep(for:.seconds(1)); if inspectorRoom { inspector=true } } }
            .modifier(ReportsVisiblePark(parkID:park.id,night:isTonight ? nil : night.id))
            .fullScreenCover(isPresented:$showsSky) { TonightSkyView(night:night,isTonight:isTonight).nyxPresentation().environment(\.nyx,palette).modifier(DebugTypeSize()) }
            .parkSaveAlert(isPresented:$persistenceError,journalUnavailable:model.journalUnavailable)
            // Again whenever the river moves on (left open past sunrise, or a night chosen beyond it), or the
            // page is handed another place, which cancels the old place's build.
            .task(id:RiverPrep(park:park.id,start:riverStart)) {
                let nights=model.nights(park,from:riverStart,count:NightPlanner.horizon)
                await model.prepareWhatsUp(nights)
                // Both skies for the river's nights, off the main thread, so a night chosen on release finds them ready.
                await SkyAhead.prepare(nights,trusted:model.astronomyIsEngine)
            }
            // Park alerts and ranger programs only where the Park Service runs the place: a saved spot asks it nothing.
            // A place abroad: its forecast by its whole 10° tile (the model's), and a place in Spotlight (`SpotlightIndexer.remember`).
            // Keyed by the place, so a page handed another place in place (a restored or routed page) asks for that one's forecast too.
            .task {
                guard !arrived else { return }
                // The zoom settles in about 0.38 s on the shared spring; the count follows it.
                if !(reduceMotion || access.crossFade) { try? await Task.sleep(for:.milliseconds(380)) }
                if !Task.isCancelled { arrived=true }
            }
            .task(id:park.id) {
                if park.isCatalogPlace { await SpotlightIndexer.remember(park,followed:Set(saved.map(\.parkID))) }
                await model.refresh([park],parkUpdates:park.nps != nil,programs:park.nps != nil,page:true)
            }
            .refreshable { await model.refresh([park],force:true,parkUpdates:park.nps != nil,programs:park.nps != nil,page:true) }
    }
    /// Room for the breakdown beside the page (`WideLayout.inspector`).
    private var inspectorRoom:Bool { WideLayout.inspector(width:width,open:inspector,regular:sizeClass == .regular,largeText:typeSize.isAccessibilitySize) }
    func showBreakdown() {
        if inspectorRoom { withAnimation(reduceMotion ? nil : NyxMotion.spring) { inspector=true } } else { breakdown=true }
    }
    private func report(_ which:ParkChapter,_ top:CGFloat) {
        tracker.tops[which]=top
        let now=ParkChapter.current(tops:tracker.tops,line:showsIndex ? 140 : 100)
        if now != chapter { chapter=now }
    }
    /// Moves the chosen night within the river's thirty; false when that would leave them.
    @discardableResult func step(_ delta:Int)->Bool {
        let next=park.date(night.id,addingDays:delta)
        guard next>=riverStart, next<park.date(riverStart,addingDays:NightPlanner.horizon) else { return false }
        withAnimation(reduceMotion ? nil : NyxMotion.spring) { selected=next }
        return true
    }
    /// The chapter in view, and a jump to another.
    private func chapterSelection(_ proxy:ScrollViewProxy)->Binding<ParkChapter> {
        Binding(get:{ chapter },set:{ target in
            chapter=target
            withAnimation(reduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo(target,anchor:.top) }
        })
    }
    /// At accessibility sizes: the same three chapters in a menu, the one in view checked.
    private var jumpMenu:some View {
        Menu {
            Picker("Chapter",selection:Binding(get:{ chapter },set:{ chapter=$0; jump=$0 })) { ForEach(ParkChapter.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline)
        } label:{ Label("Jump to a part of the page",systemImage:"list.bullet") }
        .accessibilityValue(Text(chapter.title))
    }
    private func index(_ proxy:ScrollViewProxy)->some View {
        Picker("Chapter",selection:chapterSelection(proxy)) { ForEach(ParkChapter.allCases) { Text($0.title).tag($0) } }
        .pickerStyle(.segmented)
        .padding(.horizontal,NyxMetrics.pagePadding).padding(.vertical,6)
        .frame(maxWidth:WideLayout.proseWidth)
        .frame(maxWidth:.infinity)
        // The page fades out under the picker and the bar above it, so no line reads through the
        // segments; the soft edge alone left whole lines legible under them in a centred sheet.
        .background {
            LinearGradient(stops:[.init(color:.black,location:0),.init(color:.black,location:0.8),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom)
                .padding(.bottom,-18).ignoresSafeArea(edges:.top).allowsHitTesting(false)
        }
        .accessibilityLabel("Jump to a part of the page")
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // The park's name returns to the bar once its title has scrolled away, never both at once; never
        // across iPhone Duo's fold, where the bar's centre is the crease and the hero already names the park.
        ToolbarItem(placement:.principal) {
            let shows=(titleGone || wide) && fold == nil
            // Capped as iOS caps its own bar titles, on one line, so at accessibility sizes it never runs under the buttons.
            // Out of the bar while hidden, not merely transparent: a see-through title was still found by
            // the accessibility audit (and so by VoiceOver) over the picker's dark backing. The empty point
            // keeps the item, so the system title never stands in for it.
            if shows {
                Text(park.shortName).font(.headline).lineLimit(1).minimumScaleFactor(0.8).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                Color.clear.frame(width:1,height:1).accessibilityHidden(true)
            }
        }
        if showsJumpMenu { ToolbarItem(placement:.topBarTrailing) { jumpMenu } }
        // Nothing to share until the page has its score (`ScoreGate`).
        ToolbarItem(placement:.topBarTrailing) { ShareNightMenu(night:night).disabled(model.cachesPending) }
        // iPad: this park in a window of its own, beside another (not in a park's own window).
        if SceneCommands.opensParkWindows(multipleWindows:multipleWindows,commands) {
            // A window of its own is a convenience: the first to overflow when a side bar runs short.
            if #available(iOS 27.0,*) {
                ToolbarItem(placement:.topBarTrailing) { OpenParkWindowButton(park:park,night:isTonight ? nil : night.id).labelStyle(.iconOnly).help("Open in new window") }.visibilityPriority(.low)
            } else {
                ToolbarItem(placement:.topBarTrailing) { OpenParkWindowButton(park:park,night:isTonight ? nil : night.id).labelStyle(.iconOnly).help("Open in new window") }
            }
        }
        // The breakdown beside the page, while it is open, as Plan's toggle hides the one beside the month.
        if inspector {
            ToolbarItem(placement:.topBarTrailing) {
                Button { withAnimation(reduceMotion ? nil : NyxMotion.spring) { inspector=false } } label:{ Label("Hide the breakdown",systemImage:"sidebar.trailing") }
                    .help("Hide the breakdown")
                    .accessibilityInputLabels([Text("Close breakdown"),Text("Breakdown"),Text("Score breakdown")])
            }
        }
        // Save ends the row on every release: iOS 27 pins it at the trailing edge, so iOS 26 declares it last.
        if #available(iOS 27.0,*) {
            ToolbarItem(placement:.topBarPinnedTrailing) { saveButton }
        } else { ToolbarItem(placement:.topBarTrailing) { saveButton } }
    }
    private var saveButton:some View {
        Button { guard !model.journalUnavailable else { persistenceError=true; return }; if let item=saved.first(where:{$0.parkID==park.id}) { context.delete(item) } else { context.insert(SavedPark(parkID:park.id)) }; do { try context.save(); saveChanges+=1 } catch { context.rollback();persistenceError=true } } label:{ Label(SaveWords.title(saved:isSaved,spot:park.isSavedSpot,place:park.isCatalogPlace),systemImage:isSaved ? "bookmark.fill" : "bookmark").contentTransition(.symbolEffect(.replace)) }
            .modifier(SaveButtonWords(saved:isSaved,spot:park.isSavedSpot,place:park.isCatalogPlace))
            // The bookmark fills in place (the store's change carries no animation of its own).
            .animation(NyxMotion.spring(reduced:reduceMotion),value:isSaved)
            .sensoryFeedback(.selection,trigger:saveChanges)
    }
}
/// What the river's skies are built ahead for: the place and the river's first night.
private struct RiverPrep: Hashable { let park: String; let start: Date }
/// The bookmark's words. For a park, saving it; for a spot (always kept in Your spots until it is
/// deleted), following it: a followed spot is in the widgets, reminders and on Apple Watch. A place
/// abroad is saved as a place: a town or a reserve is not a park.
private struct SaveButtonWords: ViewModifier {
    let saved: Bool
    let spot: Bool
    var place=false
    func body(content:Content)->some View {
        if spot {
            content.accessibilityLabel(SaveWords.title(saved:saved,spot:true,place:false))
                .accessibilityHint("Spots you add appear in widgets, reminders and on Apple Watch.")
                .accessibilityInputLabels(saved ? [Text("Remove"),Text("Unsave")] : [Text("Add"),Text("Save")])
        } else if place {
            content.accessibilityLabel(SaveWords.title(saved:saved,spot:false,place:true))
                .accessibilityInputLabels(saved ? [Text("Remove from saved places"),Text("Unsave")] : [Text("Save"),Text("Save place")])
        } else {
            content.accessibilityLabel(SaveWords.title(saved:saved,spot:false,place:false))
                .accessibilityInputLabels(saved ? [Text("Remove from saved places"),Text("Unsave"),Text("Unsave park")] : [Text("Save"),Text("Save park")])
        }
    }
}
/// Reports where a chapter's top sits in the scroll view, for the pinned index.
private struct ChapterTop: ViewModifier {
    let chapter: ParkChapter
    let report: (ParkChapter,CGFloat)->Void
    func body(content:Content)->some View {
        // A container, so the chapter's id and its position travel together.
        VStack(spacing:26) { content }
            .id(chapter)
            .onGeometryChange(for:CGFloat.self) { $0.frame(in:.scrollView).minY.rounded() } action:{ report(chapter,$0) }
    }
}
private final class ChapterTracker { var tops:[ParkChapter:CGFloat]=[:] }
#Preview("Detail") { let m=PlanModel();if let p=m.home { NavigationStack { ParkDetailView(park:p) }.environment(m).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).preferredColorScheme(.dark) } }
#Preview("Detail • a place abroad") {
    NavigationStack { ParkDetailView(park:WorldPreview.places[0]) }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).preferredColorScheme(.dark)
}
#Preview("Detail • a place abroad, no website, AX5") {
    NavigationStack { ParkDetailView(park:WorldPreview.places[1]) }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
}
#Preview("Detail • a place abroad, night vision") {
    NavigationStack { ParkDetailView(park:WorldPreview.places[0]) }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true)
        .environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("Detail • a place abroad, wide iPad") {
    NavigationStack { ParkDetailView(park:WorldPreview.places[0]) }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).frame(width:1180,height:820).preferredColorScheme(.dark)
}

/// iOS 27: the navigation bar recedes as the park's page scrolls down, so its sky runs edge to edge;
/// it returns on the way back up. Like the tab bar (`RootView`), it stays in place under VoiceOver,
/// Switch Control and accessibility sizes, where a bar that moves costs someone their place.
/// iOS 26 keeps the standard bar. In a sheet it stays too (`parkInSheet`): there it holds the
/// close button, and a centred sheet on iPad or iPhone Duo has no sky to run edge to edge.
private struct SkyFullBleed: ViewModifier {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.parkInSheet) private var inSheet
    /// Off in two columns, where the night's column stays put beside the scrolling detail and bars
    /// receding over one column would read as a glitch.
    var enabled=true
    /// Same view either way, so turning VoiceOver on mid-page keeps the page where it is.
    private var recedes:Bool { !voiceOver && !switchControl && !typeSize.isAccessibilitySize && !DebugScenario.isEnabled("ax5") }
    @ViewBuilder func body(content:Content)->some View {
        if #available(iOS 27.0,*), enabled, !inSheet { content.toolbarMinimizationBehavior(recedes ? .onScrollDown : .never,for:.navigationBar) } else { content }
    }
}

extension EnvironmentValues {
    /// A park's page presented in a sheet with its own close button (`ParkSheet`, the calendar's peek).
    @Entry var parkInSheet=false
}
