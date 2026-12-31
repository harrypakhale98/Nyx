import SwiftUI
import SwiftData

/// The Parks tab's list. From a US starting point it is the 63 national parks exactly as before the
/// world catalogue, with one quiet "Around the world" row at the foot that opens the rest of the
/// world by country. From anywhere else the person's own country leads, then the world by country
/// (the US parks among them). Search finds any place by name, region or country, accents folded.
/// Places abroad are scored only as their rows appear, and their forecasts are asked for only for
/// what is on screen (`OnScreen`), by whole 10° tiles (`PlanModel.refreshForecasts(for:)`).
/// What narrows the Parks list: the search, the filters and the countries opened abroad. Held by the
/// tab, so a window crossing the split's width (a rotation, a Stage Manager resize) keeps them.
struct ParksNarrowing: Equatable {
    var search=""
    var darkOnly=false
    var stepFreeOnly=DebugScenario.state=="step-free"
    var savedOnly=false
    var openCountries:Set<String>=[]
}
struct ParksView: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.modelContext) private var context
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @MotionReduced private var reduceMotion: Bool
    @Query(sort:\SavedPark.savedAt) private var saved: [SavedPark]
    /// Beside the park on a wide iPad: rows choose the park shown in the detail column instead of pushing it.
    var selection: Binding<String?>?=nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.nyxAccess) private var access
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var searchFocused: Bool
    /// The search and the narrowing switches: the tab's (`ParksTab`), so a resize that trades the split for a
    /// stack keeps them; the list's own where nothing hands them in.
    var narrowing: Binding<ParksNarrowing>?=nil
    @State private var ownNarrowing=ParksNarrowing()
    private var state:Binding<ParksNarrowing> { narrowing ?? $ownNarrowing }
    /// Where the list is scrolled, by the park row at its top: the tab's too, so the stack that replaces
    /// the split (or the split the stack) opens at the same park.
    var position: Binding<ScrollPosition>?=nil
    /// The tab's width (`ParksTab`): it changes on every turn, the list column's own only on some.
    var windowWidth=0.0
    @State private var ownPosition=ScrollPosition(idType:String.self)
    private var scroll:Binding<ScrollPosition> { position ?? $ownPosition }
    /// The list is at its top, and its scroll has settled (no finger on it, nothing still moving): the
    /// return to the top edge waits for both, so a drag from mid-list on into pull-to-refresh is never cut.
    @State private var atTop=false
    @State private var settled=true
    /// A pull-to-refresh is under way: its spinner holds the list past its top edge after the finger lifts.
    @State private var refreshing=false
    /// The park row at the list's top when its scroll last came to rest, put back when the window's width
    /// changes (`keepRow`). On iPad a turn moves the tabs between the top of the window and the sidebar,
    /// which changes the list's top inset; left to itself the list kept its offset, and the row being read
    /// slid under the search field. Widths only, the list's and the window's: a programmatic scroll can
    /// collapse the bar's search field and change the list's height and inset, so answering those too fed
    /// back into itself and kept the main thread busy (the iPad audit hung); a scroll never changes a width.
    @State private var restingTop:String?
    /// Where the park rows sit in the list's content, and which are showing, for `rowToKeep`. Not observed:
    /// a row reporting never redraws the list.
    private final class RowPlaces { var frames:[String:CGRect]=[:]; var showing:[String]=[] }
    @State private var rowPlaces=RowPlaces()
    nonisolated private static let contentSpace="parksList"
    private var search:String { state.wrappedValue.search }
    private var darkOnly:Bool { state.wrappedValue.darkOnly }
    private var stepFreeOnly:Bool { state.wrappedValue.stepFreeOnly }
    private var savedOnly:Bool { state.wrappedValue.savedOnly }
    @State private var saveFailed=false
    /// "Save a spot" is open.
    @State private var addingSpot=false
    /// A spot whose deletion waits for the person to confirm it.
    @State private var deletingSpot:Park?
    @AppStorage("parksByScore") private var byScore=false
    @Namespace private var zoom
    /// The world by country, worked out off the main thread once the catalogue is read (and again when
    /// the starting point moves to another country, which leads the list).
    @State private var groups:[CountryGroup]=[]
    /// Catalogue places matching the search (`PlanModel.searchPlaces`), and whether the limit cut them short.
    @State private var found:[Park]=[]
    @State private var foundCapped=false
    /// The countries opened in the world list, for this window.
    private var openCountries:Set<String> { state.wrappedValue.openCountries }
    /// The "Around the world" row under the US parks, open or closed, kept for the window.
    @SceneStorage("parksWorldOpen") private var worldOpen=false
    /// The catalogue rows on screen, so their forecasts are asked for and nothing else.
    @State private var onScreen=OnScreenForecasts()
    /// Worked out once per update of the list (the body reads it into `shown`): ranking 63 parks is not free.
    private var filtered:[Park] {
        let filter=ParkFilter(darkOnly:darkOnly,stepFreeOnly:stepFreeOnly)
        let savedIDs=Set(saved.map(\.parkID)), query=Park.folded(search)
        let matching=model.parks.filter { p in filter.includes(p) && (!savedOnly || savedIDs.contains(p.id)) && (query.isEmpty || p.matches(folded:query)) }
        return byScore ? model.ranked(matching) : matching
    }
    /// The person's own spots, above the parks: always, unless a filter only parks can meet is on
    /// (Dark Sky designation, step-free viewing); a search finds them by name like the parks.
    private var shownSpots:[Park] {
        guard !darkOnly, !stepFreeOnly else { return [] }
        let savedIDs=Set(saved.map(\.parkID)), query=Park.folded(search)
        return model.spots.filter { spot in (!savedOnly || savedIDs.contains(spot.id)) && (query.isEmpty || spot.matches(folded:query)) }
    }
    /// Saved parks lead the list only when nothing narrows it.
    private var searchInPage:Bool { SystemSearch.inPage(largeText:typeSize.isAccessibilitySize,nightVision:palette.nightVision) }
    private var narrowed:Bool { darkOnly || stepFreeOnly || savedOnly }
    private var showsSavedSection:Bool { !saved.isEmpty && !savedOnly && search.isEmpty && !darkOnly && !stepFreeOnly }
    /// The country that leads the world list: the starting point's, or before one is chosen this device's region.
    private var homeCountry:String {
        WorldBrowse.homeCountry(startChosen:model.startChosen,place:model.homePlace?.countryCode,park:model.home?.countryCode,region:Locale.current.region?.identifier)
    }
    /// The world is shown once the catalogue is read, and never under step-free viewing (nps.gov is its only source).
    private var worldShown:Bool { !model.catalog.isEmpty && !groups.isEmpty && !stepFreeOnly }
    /// Browsing abroad: the person's own country and the world by country take the national parks' place.
    private var abroad:Bool { worldShown && homeCountry != "US" && search.isEmpty && !savedOnly }
    /// Abroad, until the world catalogue is read (off the main thread from launch) and grouped by country:
    /// skeleton rows, never the US national parks standing in for the person's own country.
    private var awaitingWorld:Bool {
        guard homeCountry != "US", search.isEmpty, !savedOnly, !stepFreeOnly else { return false }
        return !model.catalogIsReady || (!model.catalog.isEmpty && groups.isEmpty)
    }
    /// Followed catalogue places, for "Saved for later" and "Saved places only", narrowed like the parks.
    private var savedWorld:[Park] {
        guard !model.catalog.isEmpty, !stepFreeOnly else { return [] }
        let filter=ParkFilter(darkOnly:darkOnly), query=Park.folded(search)
        return saved.compactMap { model.park($0.parkID) }.filter { $0.isCatalogPlace && filter.includes($0) && (query.isEmpty || $0.matches(folded:query)) }
    }
    /// The world by country as shown: narrowed by Dark Sky designation; from a US starting point without
    /// the curated parks (listed above it); without the saved places while "Saved for later" lists them.
    private var shownGroups:[CountryGroup] {
        guard worldShown else { return [] }
        let hidden=showsSavedSection ? Set(saved.map(\.parkID)) : []
        return WorldBrowse.narrowed(groups,darkOnly:darkOnly,curated:homeCountry != "US",hiding:hidden)
    }
    /// The scrolling list itself.
    @ViewBuilder private var list: some View {
        // Also while the offline caches are still being read after the first frame (`cachesPending`).
        let abroad:Bool=self.abroad, waiting:Bool=awaitingWorld || model.cachesPending
        let shown:[Park]=abroad || waiting ? [] : filtered, spots=shownSpots
        let savedWorld:[Park]=self.savedWorld, groups:[CountryGroup]=shownGroups
        // Under "Saved places only" the saved places that match are listed with the parks (`savedWorld`); the
        // search's other matches abroad are not saved, so they stay out.
        let found:[Park]=worldShown && !search.isEmpty && !savedOnly ? self.found.filter { ParkFilter(darkOnly:darkOnly).includes($0) } : []
        let home:String=homeCountry
        let own:CountryGroup?=abroad ? groups.first(where:{ $0.code==home }) : nil
        let others:[CountryGroup]=groups.filter { $0.code != own?.code }
        let savedParks:[Park]=showsSavedSection ? model.parks.filter { p in saved.contains { $0.parkID==p.id } } : []
        let savedListed:[Park]=showsSavedSection ? savedParks+savedWorld : []
        let line:String=countLine(abroad:abroad,parks:shown.count,places:spots.count+found.count+(savedOnly ? savedWorld.count : 0),groups:groups)
        let eyebrow:LocalizedStringKey=byScore && !abroad ? "Darkest tonight first" : "\(line)"
        let nothing:Bool=isEmpty(shown:shown,spots:spots,found:found,savedWorld:savedWorld,groups:groups,abroad:abroad)
        // The places whose rows are drawn, as `sections` draws them, for the star key's one question.
        let worldRows:[[Park]]=worldShown && worldOpen && search.isEmpty && !savedOnly ? opened(groups) : []
        let listed:[[Park]]=abroad ? [spots,savedListed,own?.places ?? []]+opened(others) : [spots,savedListed,shown,found,savedOnly ? savedWorld : []]+worldRows
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                // Waiting for the world, no count yet: "63 places" would describe only the US parks.
                if !waiting { Eyebrow(text:eyebrow) }
                if searchInPage { InlineSearchField(text:state.search,prompt:searchPrompt,focus:$searchFocused) }
                // Only worth saying when a row actually reads "Estimate", in the rows' own words, and only once
                // rows are drawn: over skeleton rows it said "unavailable" before anything was known. It follows
                // the rows (`estimateLine`), as on Tonight, so the first screen holds places.
                let note:UsualCloudsNote?=waiting || DebugScenario.state=="loading" || nothing ? nil : estimateNote(shown:shown,own:own)
                // Under Differentiate Without Color the rows' week strips draw the best nights as stars: said once,
                // above the rows, where a listed row draws a strip. At accessibility sizes the strips give way to their sentence alone.
                if access.differentiate, !typeSize.isAccessibilitySize, !waiting, !nothing, WorldBrowse.drawsWeeks(listed) { Text(NightMark.legend).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                if stepFreeOnly { Text("Parks with at least one viewing spot that nps.gov describes as step-free or partly step-free. Check with the park before you go.").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                if DebugScenario.state=="loading" || waiting { VStack(spacing:0) { ForEach(0..<5,id:\.self) { _ in SkeletonRow(); Divider().overlay(palette.rule) } } } // the real rows' rhythm, so nothing jumps when they arrive
                else if nothing || DebugScenario.state=="empty" {
                    // "Saved places only" with nothing saved: no name or filter would find a park, so say how to save one.
                    if Self.empty(savedOnly:savedOnly,nothingSaved:saved.isEmpty) == .noneSaved {
                        CalmState(symbol:"bookmark",title:"No saved places yet",message:"Open a park and tap the bookmark at the top of its page. Saved places appear here.")
                    } else { CalmState(symbol:"sparkle.magnifyingglass",title:Self.emptyTitle(stepFreeOnly:stepFreeOnly),message:narrowed ? "Try another name or widen your filters." : "Try another name.") }
                }
                else { sections(shown:shown,spots:spots,found:found,savedWorld:savedWorld,savedListed:savedListed,groups:groups,own:own,others:others,abroad:abroad) }
                if let note { estimateLine(note) }
            }
            // A filter or the sort settles the rows on the shared spring (at once under Reduce Motion: rows would travel); typing in search stays instant.
            .animation(reduceMotion ? nil : NyxMotion.spring,value:[darkOnly,stepFreeOnly,savedOnly,byScore])
            .padding(NyxMetrics.pagePadding).readableColumn()
            .coordinateSpace(.named(Self.contentSpace))
            .background { SearchEnder(request:commands?.sheetRequest?.id) }
            // VoiceOver rotors: jump straight to the parks with a closure alert, or a Pristine sky tonight.
            // The rows already on screen only: a rotor never scores the whole world.
            .accessibilityRotor(Text("Closures"),entries:rotor(spots,shown) { park in model.closure(park).map { String(localized:"\(park.shortName): \($0)") } },entryID:\.id,entryLabel:\.label)
            .accessibilityRotor(Text("Pristine nights"),entries:rotor(spots,shown) { park in
                let night=model.night(park); return night.score.value>=ScoreBand.pristine.minimum ? String(localized:"\(park.shortName), \(night.score.value)") : nil
            },entryID:\.id,entryLabel:\.label)
        }
        // On an iPhone in landscape the keyboard hides all but the first result: a drag down puts it away.
        .scrollDismissesKeyboard(.interactively)
        .scrollPosition(scroll,anchor:.top)
        // Scrolled back to the top, the list is kept at its top, not at its first park (which would hide what
        // is above it). Only the person's scroll: a list just built, still at zero, keeps the park it was handed.
        // Once the scroll settles there, so a drag under way is never interrupted.
        .onScrollGeometryChange(for:Bool.self) { $0.contentOffset.y+$0.contentInsets.top<=1 } action:{ _,top in atTop=top; keepTop(top:top,settled:settled) }
        .onScrollTargetVisibilityChange(idType:String.self) { rowPlaces.showing=$0 }
        .onScrollPhaseChange { _,phase,context in
            settled = phase == .idle; keepTop(top:atTop,settled:phase == .idle)
            guard phase == .idle else { return }
            let edge=context.geometry.contentOffset.y+context.geometry.contentInsets.top
            restingTop=atTop ? nil : scroll.wrappedValue.viewID(type:String.self).map { Self.rowToKeep($0,showing:rowPlaces.showing,frames:rowPlaces.frames,edge:edge) }
        }
        .onGeometryChange(for:Double.self) { ($0.size.width*2).rounded()/2 } action:{ old,new in keepRow(from:old,to:new) }
        .onChange(of:windowWidth) { old,new in keepRow(from:old,to:new) }
        .restsDecorationWhileScrolling()
        .background(NightBackground(veil:0.45)).navigationTitle("Parks").navigationBarTitleDisplayMode(.inline)
            .modifier(SystemSearch(text:state.search,focused:$searchFocused,prompt:searchPrompt,enabled:!searchInPage))
    }
    /// Back at the top by the person's own scroll, and settled: the list is kept at its top edge. Not while
    /// a refresh runs: a pull begun mid-list reads as at the top, and settles to idle, with the spinner
    /// still showing, and a scroll to the edge then could take the spinner's room from under it. Once the
    /// refresh ends, the list is kept at its top as any settled scroll there is (`refreshable` below).
    private func keepTop(top:Bool,settled:Bool) {
        if top, settled, !refreshing, scroll.wrappedValue.isPositionedByUser, scroll.wrappedValue.viewID != nil { scroll.wrappedValue.scrollTo(edge:.top) }
    }
    /// After a change of width (a turn, a Stage Manager resize, the sidebar), the row that was at the top
    /// is put back at the top, once per change. Not mid-scroll or mid-refresh, and not at the list's top edge,
    /// which `keepTop` holds.
    private func keepRow(from old:Double,to new:Double) {
        guard Self.keepsRow(oldWidth:old,newWidth:new,settled:settled,refreshing:refreshing), let restingTop else { return }
        scroll.wrappedValue.scrollTo(id:restingTop,anchor:.top)
    }
    /// The row to put back after a width change: SwiftUI's pick for the top row (`top`), unless half of it or
    /// more is above `edge`, where the list's bars end. SwiftUI counts what is behind the search field as
    /// showing but scrolls a row to below it, so a row all but hidden there came back whole. Then the highest
    /// row `showing` that is more than half below. `frames` and `edge` are in the list's content.
    nonisolated static func rowToKeep(_ top:String,showing:[String],frames:[String:CGRect],edge:Double)->String {
        guard let frame=frames[top], frame.midY<=edge else { return top }
        let below=showing.compactMap { id in frames[id].map { (id:id,frame:$0) } }.filter { $0.frame.midY>edge }
        return below.min { $0.frame.minY<$1.frame.minY }?.id ?? top
    }
    /// A row the list's position can be kept by: it reports where it sits in the list's content.
    private func placed(_ row:some View,id:String)->some View {
        row.onGeometryChange(for:CGRect.self) { $0.frame(in:.named(Self.contentSpace)) } action:{ rowPlaces.frames[id]=$0 }
    }
    /// Whether a width change puts the resting row back: a real change (half a point or more), with the
    /// scroll at rest and no refresh under way.
    nonisolated static func keepsRow(oldWidth:Double,newWidth:Double,settled:Bool,refreshing:Bool)->Bool {
        oldWidth>0 && abs(newWidth-oldWidth)>=0.5 && settled && !refreshing
    }
    var body: some View {
        withWorld(list)
            .sheet(isPresented:$addingSpot) { SaveSpotView().nyxPresentation() }
            .confirmationDialog(deletingSpot.map { String(localized:"Delete \($0.shortName)?") } ?? "",isPresented:Binding(get:{ deletingSpot != nil },set:{ if !$0 { deletingSpot=nil } }),titleVisibility:.visible,presenting:deletingSpot) { spot in
                Button("Delete spot",role:.destructive) { deleteSpot(spot) }
                Button("Cancel",role:.cancel) {}
            } message:{ _ in Text("It leaves your saved places, widgets and reminders. Journal entries written there keep their words and photos.") }
            .parkSaveAlert(isPresented:$saveFailed,journalUnavailable:model.journalUnavailable)
            // ⌘F from anywhere in the window.
            .onChange(of:commands?.searchRequest) { _,_ in focusSearchIfAsked() }
            .onAppear { focusSearchIfAsked() }
            // One request brings cloud forecasts for all 63 parks, so every score can include clouds.
            .task { await model.refresh(model.parks,parkUpdates:false) }
            .refreshable {
                refreshing=true
                await refreshAll()
                refreshing=false
                keepTop(top:atTop,settled:settled)
            }
            // One menu beside the map: sorting, narrowing and saving a spot are all occasional, and three
            // buttons beside the map's left the title as "Par…" at accessibility sizes. On iOS 27 it is the
            // system's own overflow menu (the ellipsis is reserved for it), on iOS 26 a menu of its own.
            .toolbar {
                if #available(iOS 27.0,*) {
                    ToolbarOverflowMenu { listOptions }
                } else {
                    ToolbarItem(placement:.topBarTrailing) { Menu { listOptions } label:{ Label("Sort and filter",systemImage:"ellipsis") }
                        .accessibilityLabel("Sort and filter parks").accessibilityInputLabels([Text("Filter"),Text("Sort"),Text("Sort and filter"),Text("Save a spot")]) }
                }
            }
            .navigationDestination(for:Park.self) { park in ParkDetailView(park:park).modifier(ParkTransition(sourceID:park.id,namespace:zoom)) }
    }
    /// Sorting, the narrowing switches and a new spot: the toolbar's one menu.
    @ViewBuilder private var listOptions: some View {
        // Abroad the list is by country and name; the darkest place within reach tonight is Tonight's answer.
        if !abroad { Picker("Sort",selection:$byScore) { Label("Name",systemImage:"textformat").tag(false); Label("Darkest tonight",systemImage:"moon.stars").tag(true) } }
        Section { Toggle("Dark Sky designated only",isOn:state.darkOnly); Toggle("Step-free viewing",isOn:state.stepFreeOnly); Toggle("Saved places only",isOn:state.savedOnly) }
        Section {
            Button { addingSpot=true } label:{ Label("Save a spot",systemImage:"mappin.and.ellipse") }
                .accessibilityInputLabels([Text("Save a spot"),Text("Add a spot"),Text("New spot")])
        }
    }
    /// The list's sections under its eyebrow: your spots, saved places, then the parks or the world.
    @ViewBuilder private func sections(shown:[Park],spots:[Park],found:[Park],savedWorld:[Park],savedListed:[Park],groups:[CountryGroup],own:CountryGroup?,others:[CountryGroup],abroad:Bool)->some View {
        // Your spots: the places the person saved, scored like the parks, then a way to add another.
        // Rows and hairlines in their own stacks, as in the park list below, so all three keep one rhythm.
        if !spots.isEmpty {
            Eyebrow(text:"Your spots")
            VStack(spacing:0) {
                ForEach(spots) { spot in link(spot); Divider().overlay(palette.rule) }
                if search.isEmpty { addSpotRow }
            }
        }
        if showsSavedSection {
            Eyebrow(text:"Saved for later")
            VStack(spacing:0) { ForEach(savedListed) { p in savedRow(p); Divider().overlay(palette.rule) } }
        }
        if abroad { abroadSections(own:own,others:others) }
        else { homeSections(shown:shown,spots:spots,found:found,savedWorld:savedWorld,groups:groups) }
    }
    /// A saved place above the list: a park with its week, a place abroad as in the world list.
    @ViewBuilder private func savedRow(_ place:Park)->some View {
        if place.isCatalogPlace { worldRow(place,divided:false) } else { link(place) }
    }
    /// Abroad: the person's own country first, then the rest of the world by country.
    @ViewBuilder private func abroadSections(own:CountryGroup?,others:[CountryGroup])->some View {
        if let own {
            Eyebrow(text:"\(own.name)")
            LazyVStack(spacing:0) { ForEach(own.places) { p in placed(worldRow(p),id:p.id) } }.scrollTargetLayout()
        }
        if !others.isEmpty {
            Eyebrow(text:"Around the world")
            Text(WorldBrowse.summary(others)).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            countries(others)
        }
    }
    /// From a US starting point (or while searching or narrowing to saved places): the national parks
    /// as before, the search's matches abroad, and one row that opens the world.
    @ViewBuilder private func homeSections(shown:[Park],spots:[Park],found:[Park],savedWorld:[Park],groups:[CountryGroup])->some View {
        let fromUS=homeCountry=="US"
        // Searching from abroad, the places that match come first; the US parks follow.
        if !fromUS, !found.isEmpty { foundSection(found,heading:!spots.isEmpty) }
        if !shown.isEmpty || (savedOnly && !savedWorld.isEmpty) {
            let rows=shown.filter { p in !(showsSavedSection && saved.contains { $0.parkID==p.id }) }
            // By score only, and not where saved places abroad follow the parks under the same heading.
            let last=byScore && !(savedOnly && !savedWorld.isEmpty) ? NightPlanner.partedAtNight(rows) { $0 }.last.first?.id : nil
            if !spots.isEmpty || showsSavedSection || (!fromUS && !found.isEmpty) { Eyebrow(text:Self.heading(savedAbroad:savedOnly && !savedWorld.isEmpty)) }
            LazyVStack(spacing:0) {
                ForEach(rows) { p in if p.id==last { ListedLastHeading() }; placed(link(p),id:p.id); Divider().overlay(palette.rule) }
                if savedOnly { ForEach(savedWorld) { p in placed(worldRow(p),id:p.id) } }
            }
            // The rows the list's position is kept by (`position`).
            .scrollTargetLayout()
        }
        if fromUS, !found.isEmpty { foundSection(found,heading:true) }
        // From a US starting point the world waits behind one row, so the list reads as it always has.
        if worldShown, search.isEmpty, !savedOnly, !groups.isEmpty { worldEntry(groups) }
    }
    /// The world catalogue's work for the list: grouping by country off the main thread (once the
    /// catalogue is read, and again for another home country), and the search's matches abroad.
    private func withWorld(_ content:some View)->some View {
        content
            .task(id:"\(model.catalog.count)|\(homeCountry)") { await group() }
            .task(id:"\(model.catalog.count)|\(search)") { searchWorld() }
    }
    private func group() async {
        guard !model.catalog.isEmpty else { groups=[]; return }
        let places:[Park]=model.parks+model.catalog, home:String=homeCountry
        let grouped=await Task.detached(priority:.userInitiated) { WorldBrowse.groups(places,home:home) }.value
        // A newer catalogue or home country has started its own grouping: this one is out of date.
        guard !Task.isCancelled else { return }
        groups=grouped
    }
    /// The catalogue's matches for the search, once per change of the words (folded and ranked by the model).
    private func searchWorld() {
        guard !search.isEmpty, !model.catalog.isEmpty else { found=[]; foundCapped=false; return }
        let results=model.searchPlaces(search,limit:WorldBrowse.searchLimit)
        found=results.filter(\.isCatalogPlace); foundCapped=results.count>=WorldBrowse.searchLimit
    }
    /// Pull to refresh: the parks' forecasts, and the places abroad on screen.
    private func refreshAll() async {
        await model.refresh(model.parks,force:true,parkUpdates:false)
        let visible=onScreen.visible
        if !visible.isEmpty { await model.refreshForecasts(for:visible,force:true) }
    }
    /// With the world catalogue the search reaches every country, so the prompt says so.
    private var searchPrompt:LocalizedStringKey { model.catalog.isEmpty ? "Park or state" : "Park, region or country" }
    /// Why the list is empty: nothing saved under "Saved places only", else a search or filters that match nothing.
    enum Empty { case search, noneSaved }
    static func empty(savedOnly:Bool,nothingSaved:Bool)->Empty { savedOnly && nothingSaved ? .noneSaved : .search }
    /// The search and the filters reach every place Nyx can look up; step-free viewing, only the national parks.
    static func emptyTitle(stepFreeOnly:Bool)->LocalizedStringKey { stepFreeOnly ? "No parks in this sky" : "No places in this sky" }
    /// The heading over the national parks; under "Saved places only" with places abroad among them, over all that is saved.
    static func heading(savedAbroad:Bool)->LocalizedStringKey { savedAbroad ? "Saved for later" : "US national parks" }
    /// Nothing to list: the calm empty state instead.
    private func isEmpty(shown:[Park],spots:[Park],found:[Park],savedWorld:[Park],groups:[CountryGroup],abroad:Bool)->Bool {
        guard shown.isEmpty, spots.isEmpty, found.isEmpty else { return false }
        if savedOnly, !savedWorld.isEmpty { return false }
        return abroad ? groups.isEmpty : true
    }
    /// The eyebrow's count: the 63 parks from a US starting point, exactly as before; from anywhere
    /// else, once the catalogue is read, every place Nyx can look up ("3,422 places to look up").
    /// `places`: the rows that are not national parks (spots, saved and found places of the world).
    private func countLine(abroad:Bool,parks:Int,places:Int,groups:[CountryGroup])->String {
        Self.countLine(parks:parks,places:abroad ? groups.reduce(0) { $0+$1.places.count } : places,
                       allParks:model.parks.count,allPlaces:model.parks.count+model.catalog.count,allSpots:model.spots.count,
                       world:worldShown && homeCountry != "US",narrowed:narrowed)
    }
    private func estimateLine(_ note:UsualCloudsNote)->some View {
        Text(note.estimate).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
    }
    /// "Estimate" is explained when a row on screen reads it: the parks as before, or abroad the first
    /// rows of the person's own country (already scored, being the first on screen; never the whole country).
    private func estimateNote(shown:[Park],own:CountryGroup?)->UsualCloudsNote? {
        UsualCloudsNote((shown+(own?.places.prefix(6) ?? [])).map { model.night($0) })
    }
    /// The eyebrow over the list: "63 places to look up", or while a filter narrows it every row it lists:
    /// "12 of 63 parks" where all are national parks, "3 of 3,424 places" once one is not, or in the world's list (`world`).
    /// The person's own spots are listed, so a narrowed total holds them too; they are nothing to look up.
    nonisolated static func countLine(parks:Int,places:Int,allParks:Int,allPlaces:Int,allSpots:Int,world:Bool,narrowed:Bool)->String {
        if !narrowed { return String(localized:"\(world ? allPlaces : allParks) places to look up") }
        if world || places>0 { return String(localized:"\(parks+places) of \(allPlaces+allSpots) places",comment:"Over the Parks list while a filter narrows it: how many places it lists, of all that Nyx knows. A place is a park, a dark-sky place or a spot the person saved.") }
        return String(localized:"\(parks) of \(allParks) parks")
    }
    struct RotorPark: Identifiable { let id: String; let label: String }
    /// One rotor stop for each park on screen that `label` names, in the order shown.
    private func rotor(_ spots:[Park],_ shown:[Park],_ label:(Park)->String?)->[RotorPark] {
        // Only VoiceOver reads a rotor: without it, every update would still score and word each row for nothing.
        guard voiceOver else { return [] }
        let sectioned = showsSavedSection
        let first=sectioned ? model.parks.filter { p in saved.contains { $0.parkID==p.id } } : []
        let rest=shown.filter { p in !(sectioned && saved.contains { $0.parkID==p.id }) }
        return (spots+first+rest).compactMap { park in label(park).map { RotorPark(id:park.id,label:$0) } }
    }
    /// The search's matches in the world catalogue, with a word when the list was cut short.
    @ViewBuilder private func foundSection(_ found:[Park],heading:Bool)->some View {
        if heading { Eyebrow(text:"Around the world") }
        LazyVStack(spacing:0) { ForEach(found) { p in worldRow(p) } }
        if foundCapped { Text("The first \(WorldBrowse.searchLimit) matches. Add a word to narrow them.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
    }
    /// From a US starting point: one row under the parks that opens the world by country.
    @ViewBuilder private func worldEntry(_ groups:[CountryGroup])->some View {
        let summary=WorldBrowse.summary(groups)
        Button { withAnimation(reduceMotion ? nil : NyxMotion.spring) { worldOpen.toggle() } } label:{
            HStack(alignment:.center,spacing:12) {
                Image(systemName:"globe").font(.title3).foregroundStyle(palette.ink).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text("Around the world").font(.system(.title3,design:.serif)).foregroundStyle(palette.ink)
                    Text(summary).font(.caption).foregroundStyle(palette.muted)
                }.multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:8)
                Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                    .rotationEffect(.degrees(worldOpen ? 90 : 0)).accessibilityHidden(true)
            }
            .padding(.vertical,14).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverEffect(.highlight).padding(.top,6)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Around the world")
        .accessibilityValue(summary+", "+(worldOpen ? String(localized:"Expanded") : String(localized:"Collapsed")))
        .accessibilityAddTraits([.isButton,.isHeader])
        .accessibilityHint(worldOpen ? "Hides the places abroad." : "Shows parks and dark-sky places in other countries, by country.")
        .sensoryFeedback(.selection,trigger:worldOpen)
        if worldOpen { countries(groups) }
    }
    /// The places of the countries opened in place.
    private func opened(_ groups:[CountryGroup])->[[Park]] { groups.filter { openCountries.contains($0.code) }.map(\.places) }
    /// Countries as rows that open in place, and the open ones' places under them: one lazy stack,
    /// so only the rows on screen are built, and only they are scored.
    private func countries(_ groups:[CountryGroup])->some View {
        LazyVStack(spacing:0) {
            ForEach(WorldBrowse.rows(groups,open:openCountries)) { row in
                switch row {
                case .country(let group,let open): countryRow(group,open:open); Divider().overlay(palette.rule)
                case .place(let place): worldRow(place)
                }
            }
        }
    }
    /// A country opening with more rows than this inserts them without animation.
    private static let animatedRows=40
    private func countryRow(_ group:CountryGroup,open:Bool)->some View {
        Button {
            // A big country adds hundreds of lazy rows: they appear at once, and only the chevron turns.
            let toggle:()->Void={ if open { state.wrappedValue.openCountries.remove(group.code); return }; state.wrappedValue.openCountries.insert(group.code) }
            // The chevron animates itself (below), so the rows can go in without a transaction.
            if group.places.count>Self.animatedRows { toggle() } else { withAnimation(reduceMotion ? nil : NyxMotion.spring,toggle) }
        } label:{
            HStack(alignment:.firstTextBaseline,spacing:12) {
                Text(group.name).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:8)
                Text(group.places.count,format:.number).font(.subheadline).monospacedDigit().foregroundStyle(palette.muted).fixedSize()
                Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted)
                    .rotationEffect(.degrees(open ? 90 : 0)).animation(reduceMotion ? nil : NyxMotion.spring,value:open).accessibilityHidden(true)
            }
            .padding(.vertical,14).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverEffect(.highlight)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(group.name)
        .accessibilityValue(group.places.count.formatted()+", "+(open ? String(localized:"Expanded") : String(localized:"Collapsed")))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(open ? "Hides its places." : "Shows its parks and dark-sky places.")
        .sensoryFeedback(.selection,trigger:open)
    }
    /// A catalogue place (or, abroad, a US park in its country) in the world list: tonight's score only,
    /// no week strip (seven nights a row would be seven times the work while scrolling), and its
    /// forecast asked for while it is on screen.
    @ViewBuilder private func worldRow(_ place:Park,divided:Bool=true)->some View {
        link(place,week:!place.isCatalogPlace)
            .onAppear { onScreen.appeared(place,model:model) }
            .onDisappear { onScreen.disappeared(place.id) }
        if divided { Divider().overlay(palette.rule) }
    }
    /// "Save another spot", under the spots already saved.
    private var addSpotRow: some View {
        Button { addingSpot=true } label:{
            Label("Save another spot",systemImage:"plus").font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).hoverEffect(.highlight)
    }
    /// Deletes a spot from the list's menu, after the person confirmed it.
    private func deleteSpot(_ spot:Park) {
        deletingSpot=nil
        guard !model.journalUnavailable else { saveFailed=true; return }
        do {
            try SavedSpots.delete(spot.id,in:context)
            if selection?.wrappedValue == spot.id { selection?.wrappedValue=nil }
        } catch { saveFailed=true }
    }
    /// Every row is the park row the rest of the app has (`parkRowActions`): its menu, with deleting a
    /// spot, which this list confirms, the highlight under a pointer, and the park dragged onto Plan
    /// (its month), Journal (a new entry) or out as its name.
    @ViewBuilder private func link(_ park:Park,week:Bool=true)->some View {
        let row=ParkRow(night:model.night(park),closure:model.closure(park),week:week ? model.nights(park,from:model.tonight(park),count:7) : [],stepFree:stepFreeOnly)
        if let selection {
            let chosen=selection.wrappedValue==park.id
            Button { selection.wrappedValue=park.id } label:{
                row.padding(.horizontal,12).background { if chosen {
                    // Through night vision's red a brighter fill would take the row's quieter words under 4.5:1: an outline says it instead.
                    RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).fill(palette.ink.opacity(palette.nightVision ? 0.05 : 0.1))
                        .overlay { if palette.nightVision || palette.highContrast { RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).strokeBorder(palette.line,lineWidth:0.8*palette.stroke) } }
                } }.padding(.horizontal,-12)
                    .contentShape(.hoverEffect,RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).inset(by:-2))
            }.buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .parkRowActions(park,deleteSpot:{ deletingSpot=$0 }) { saveFailed=true }
        } else {
            NavigationLink(value:park) { row }.buttonStyle(.plain).matchedTransitionSource(id:park.id,in:zoom)
                .parkRowActions(park,deleteSpot:{ deletingSpot=$0 }) { saveFailed=true }
        }
    }
    private func focusSearchIfAsked() {
        guard commands?.takeSearch() == true else { return }
        Task { try? await Task.sleep(for:.milliseconds(250)); searchFocused=true }
    }
}

/// The bookmark's words, one place for the list's menu and a place's page: saving a park, adding a
/// spot to widgets and reminders ("follow" is kept for a night on the Lock Screen), saving a place abroad (a town or a reserve is not a park).
/// A park is saved as a park, and taken out of the saved places, the list every kind of place shares.
enum SaveWords {
    static func title(saved:Bool,spot:Bool,place:Bool)->LocalizedStringKey {
        if spot { return saved ? "Remove from widgets and reminders" : "Add to widgets and reminders" }
        if place { return saved ? "Remove from saved places" : "Save place" }
        return saved ? "Remove from saved places" : "Save park"
    }
}

/// One country of the world list: its code, its name in the reader's language, its places by name.
nonisolated struct CountryGroup: Identifiable, Hashable, Sendable {
    let code: String
    let name: String
    let places: [Park]
    var id: String { code }
}

/// The world list's order and shape, apart from the view so it can be tested.
nonisolated enum WorldBrowse {
    /// How many catalogue matches a search shows at once.
    static let searchLimit=50
    /// Whether any of the listed places draws a week strip, whose best nights Differentiate Without Color
    /// turns into stars: a US park or a saved spot does; a catalogue place shows tonight's score alone (`worldRow`).
    static func drawsWeeks(_ lists:[[Park]])->Bool { lists.contains { $0.contains { !$0.isCatalogPlace } } }
    /// The country that leads: the starting city's, or a starting park's; before a starting point is
    /// chosen, this device's region (the example park is in the US for everyone). The US when unknown, and
    /// for its territories (`HomeRegion`): from San Juan or Guam the national parks are not abroad.
    static func homeCountry(startChosen:Bool,place:String?,park:String?,region:String?)->String {
        let code=startChosen ? (place ?? park) : region
        return code.map { $0.uppercased() }.flatMap { $0.count==2 && !HomeRegion.isUS($0) ? $0 : nil } ?? "US"
    }
    /// Places by country: the home country first, then the others alphabetically by their name in the
    /// reader's language; within a country, by the name each row shows (`shownBefore`).
    static func groups(_ places:[Park],home:String?,name:(String)->String = StartingPlaces.countryName)->[CountryGroup] {
        let byCountry=Dictionary(grouping:places) { $0.countryCode.uppercased() }
        let groups=byCountry.map { code,list in
            // Each place's shown name worked out once, not once per comparison.
            let keyed=list.map { (place:$0,shown:$0.shortName) }
            return CountryGroup(code:code,name:code.isEmpty ? String(localized:"Elsewhere") : name(code),
                                places:keyed.sorted { shownBefore($0.place,$1.place,shown:($0.shown,$1.shown)) }.map(\.place))
        }
        let home=home?.uppercased()
        return groups.sorted { a,b in
            if (a.code==home) != (b.code==home) { return a.code==home }
            let order=a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.code<b.code : order == .orderedAscending
        }
    }
    /// The order a list shows places in: by the name its rows show (`shortName`, in the reader's language:
    /// "Bayerischer Wald" before "Rhön", whatever their full names), accents and case folded and numbers in
    /// order; then by the full name, then the id. The world list and the search's ties both use it.
    static func shownBefore(_ a:Park,_ b:Park)->Bool { shownBefore(a,b,shown:(a.shortName,b.shortName)) }
    private static func shownBefore(_ a:Park,_ b:Park,shown:(String,String))->Bool {
        let order=shown.0.localizedStandardCompare(shown.1)
        if order != .orderedSame { return order == .orderedAscending }
        let full=a.name.localizedStandardCompare(b.name)
        return full == .orderedSame ? a.id<b.id : full == .orderedAscending
    }
    /// The groups as shown: Dark Sky designated only when asked, the curated parks only when they are
    /// not listed above (`curated`), `hiding` the places listed elsewhere; empty countries dropped.
    static func narrowed(_ groups:[CountryGroup],darkOnly:Bool,curated:Bool,hiding:Set<String>)->[CountryGroup] {
        groups.compactMap { group in
            let places=group.places.filter { (curated || !$0.curated) && (!darkOnly || $0.darkSkyDesignated) && !hiding.contains($0.id) }
            return places.isEmpty ? nil : CountryGroup(code:group.code,name:group.name,places:places)
        }
    }
    /// One row of the world list: a country (open or not), or a place of an open country.
    enum Row: Identifiable, Hashable, Sendable {
        case country(CountryGroup,open:Bool)
        case place(Park)
        var id: String {
            switch self {
            case .country(let group,_): "country:"+group.code
            case .place(let place): place.id
            }
        }
    }
    /// Every country, and under each open one its places. A closed country adds no place rows, so
    /// nothing of it is built or scored.
    static func rows(_ groups:[CountryGroup],open:Set<String>)->[Row] {
        groups.flatMap { group in
            let isOpen=open.contains(group.code)
            return [Row.country(group,open:isOpen)]+(isOpen ? group.places.map(Row.place) : [])
        }
    }
    /// "3,359 parks and dark-sky places in 172 countries".
    static func summary(_ groups:[CountryGroup])->String {
        let places=groups.reduce(0) { $0+$1.places.count }
        return String(localized:"\(places) parks and dark-sky places in \(groups.count) countries")
    }
}

/// The catalogue rows on screen, in the order they appeared, and which of them have had their
/// forecasts asked for. A row is asked for once, when it first appears; never one that is not on
/// screen, so scrolling past a country costs only what was seen.
nonisolated struct OnScreen: Sendable {
    /// At most this many places in one call to the model (which asks by whole tiles in any case).
    static let batch=60
    private(set) var visible:[Park]=[]
    private(set) var requested:Set<String>=[]
    mutating func appeared(_ place:Park) { if !visible.contains(where:{ $0.id==place.id }) { visible.append(place) } }
    mutating func disappeared(_ id:String) { visible.removeAll { $0.id==id } }
    /// The rows on screen not yet asked for, oldest first, at most `limit`; marked as asked.
    mutating func takeUnrequested(limit:Int=OnScreen.batch)->[Park] {
        let fresh=Array(visible.filter { !requested.contains($0.id) }.prefix(limit))
        requested.formUnion(fresh.map(\.id))
        return fresh
    }
    /// Of a map's places (all on screen at once, so none "appears"), the catalogue places not yet
    /// asked for, in the map's order; marked as asked. Curated parks and spots have their own requests.
    mutating func takeUnrequested(from places:[Park])->[Park] {
        let fresh=places.filter { $0.isCatalogPlace && !requested.contains($0.id) }
        requested.formUnion(fresh.map(\.id))
        return fresh
    }
}

/// `OnScreen` for the list, held outside observation so rows coming and going never redraw it. Asks
/// the model once scrolling has settled for a moment (`settle`), not for every row that flies past.
@MainActor final class OnScreenForecasts {
    private var window=OnScreen()
    private var pending:Task<Void,Never>?
    static let settle=Duration.milliseconds(700)
    var visible:[Park] { window.visible }
    func appeared(_ place:Park,model:PlanModel) {
        window.appeared(place)
        pending?.cancel()
        pending=Task { [weak self] in
            try? await Task.sleep(for:Self.settle)
            guard !Task.isCancelled, let self else { return }
            let batch=self.window.takeUnrequested()
            if !batch.isEmpty { await model.refreshForecasts(for:batch) }
        }
    }
    func disappeared(_ id:String) { window.disappeared(id) }
    /// For a map: call once it has settled (`settle`) on an area. Asks for the catalogue places it
    /// draws that have not been asked for yet; the model asks by whole tiles within its budget.
    func shown(_ places:[Park],model:PlanModel) async {
        let batch=window.takeUnrequested(from:places)
        if !batch.isEmpty { await model.refreshForecasts(for:batch) }
    }
}

#Preview("Parks") { NavigationStack { ParksView() }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).preferredColorScheme(.dark) }
#Preview("Parks • AX5") { NavigationStack { ParksView() }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Parks • night vision") {
    NavigationStack { ParksView() }.environment(PlanModel()).modelContainer(for:[SavedPark.self,JournalEntry.self],inMemory:true)
        .environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("World rows • a country open") {
    @Previewable @State var open:Set<String>=["ES"]
    let groups=WorldBrowse.groups(WorldPreview.places,home:"ES")
    ScrollView { LazyVStack(alignment:.leading,spacing:0) {
        ForEach(WorldBrowse.rows(groups,open:open)) { row in
            switch row {
            case .country(let group,let isOpen): Button(group.name) { if isOpen { open.remove(group.code) } else { open.insert(group.code) } }.frame(minHeight:44)
            case .place(let place): ParkRow(night:PlanModel().night(place))
            }
        }
    }.padding(24) }.background(.black).preferredColorScheme(.dark)
}
