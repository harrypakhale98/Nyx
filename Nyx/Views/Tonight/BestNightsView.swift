import SwiftUI

/// Plan's first mode, "Best nights": the best night of the next 30 among every place in reach of the
/// one starting point and radius, then each other place at its best. Worked out on this device from
/// the forecasts at hand (a refresh that is due is asked for, as the trip planner does) and each
/// place's usual clouds; nothing it ranks changes Tonight's answer or what the widgets and Apple Watch follow.
struct BestNightsView: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @MotionReduced private var reduceMotion: Bool
    @State private var ranking:BestNightsInReach?
    /// A save from a place's menu could not be stored.
    @State private var saveFailed=false
    @State private var choosing=false
    @State private var explaining=false
    @State private var width=0.0
    @Environment(\.verticalSizeClass) private var verticalSize
    /// A short window (an iPhone in landscape): the answer's score must clear the tab bar, so nothing stands above it.
    private var short:Bool { verticalSize == .compact }
    private var wide:Bool { WideLayout.columns(width:width,largeText:typeSize.isAccessibilitySize,compactHeight:short)==2 }
    /// Abroad or near a border, the world catalogue must arrive before "in reach" means anything
    /// (`PlanModel.awaitingWorld`); and caches the loader is about to replace are never ranked (Tonight waits for the same).
    private var loading:Bool { DebugScenario.state=="loading" || model.rankingKey == nil }
    /// Ranked again when the places in reach, the radius, the night or the data change (`PlanModel.rankingKey`).
    private var key:String { loading ? "loading" : model.rankingKey ?? "loading" }
    var body: some View {
        ScrollView {
            if wide {
                // The two columns meet at iPhone Duo's fold on its inner display, half open or flat. The
                // answer leads the first column, above where it is measured from; the places follow beside it.
                FoldColumns(narrow:.leading,narrowMax:420,spacing:NyxMetrics.columnGap) {
                    VStack(alignment:.leading,spacing:24) { if short { answer; intro } else { intro; answer }; startingPoint }.frame(maxWidth:.infinity,alignment:.leading)
                    VStack(alignment:.leading,spacing:24) { others }.frame(maxWidth:.infinity)
                }.padding(.horizontal,NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).padding(.top,short ? 8 : NyxMetrics.pagePadding).readableColumn(WideLayout.twoColumnMaximum)
            } else {
                VStack(alignment:.leading,spacing:24) {
                    // At accessibility sizes the answer comes first, so its score is on the first screen.
                    if typeSize.isAccessibilitySize { answer; intro } else { intro; answer }
                    others
                    startingPoint
                }.padding(NyxMetrics.pagePadding).readableColumn()
            }
        }
        .measuringWidth($width)
        .foldSource()
        .defaultScrollAnchor(DebugScenario.isEnabled("bottom") ? .bottom : .top)
        .background(NightBackground(seed:"best",park:ranking?.best?.park,night:ranking?.best?.id))
        .modifier(StartingPointSheets(choosing:$choosing,explaining:$explaining))
        .parkSaveAlert(isPresented:$saveFailed,journalUnavailable:model.journalUnavailable)
        .task(id:key) { await rank(key); if !Task.isCancelled { await model.followShower() } }
        // Cached forecasts are enough to rank; a refresh that is already due arrives in the background.
        // Closures rank as well as show, so the parks' alerts are asked for here as on a park's page; a
        // capture reads the cached ones (`refreshParkUpdates` asks the network only when live).
        .task {
            if DebugScenario.screen == nil { await model.refreshForecasts(watching:[]) }
            await model.refreshParkUpdates([])
        }
    }
    /// One plain line on what this mode answers; Plan's bar already names the page. Before a starting
    /// point is chosen the answer is from the example town, and says so, as Tonight does; the town's
    /// name is left to the starting point panel under it.
    private var intro:some View {
        VStack(alignment:.leading,spacing:6) {
            Text("The darkest night at each place in reach, over the next 30 nights.").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            // The place itself is named once, by the starting point panel just below ("From …").
            if !model.startChosen { Text("An example until you choose where you start from.").font(.caption.weight(.medium)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true) }
        }
    }
    private var startingPoint:some View {
        StartingPointPanel(heading:true,choose:{ choosing=true },nearMe:{ StartingPointSheets.nearMe(model) { explaining=true } })
    }
    /// The best night in reach, or why there is none yet.
    @ViewBuilder private var answer:some View {
        if !loading, let ranking, let best=ranking.best {
            // The next meteor shower, in a row of its own under the hero: where its place and night are the hero's, the row says only the shower.
            let shower=model.showerInReach()?.plan, led=shower?.isLed(by:best) ?? false
            VStack(alignment:.leading,spacing:20) {
                BestNightHero(night:best,closure:ranking.closures[best.park.id],danger:model.danger(best.park),unchecked:model.uncheckedNote(best.park)) { saveFailed=true }
                // Also with a shower close and nowhere good to see it: worth being told not to drive for. Quiet weeks say nothing.
                if let shower, shower.state != .quiet { ShowerRowLink(plan:shower,row:shower.rows.first,led:led,unchecked:shower.rows.first.flatMap { $0.id == best.park.id ? nil : model.uncheckedNote($0.park) }) }
            }
        } else if !loading, ranking != nil {
            CalmState(symbol:"moon.stars",title:"A little farther from here",message:"No parks or dark-sky places fall inside this radius. Widen it or choose a different starting point.")
        } else {
            // Gone at once when the answer lands: faded out beside the arriving rows it could be left behind.
            ProgressView().frame(maxWidth:.infinity,minHeight:120).accessibilityLabel("Ranking the nights in reach").transition(.identity)
        }
    }
    /// The hero is the first place; the list goes on from the second.
    @ViewBuilder private var others:some View {
        if !loading, let ranking, ranking.best != nil {
            let others=Array(ranking.rows.dropFirst())
            VStack(alignment:.leading,spacing:12) {
                if !others.isEmpty {
                    Eyebrow(text:"Other places, each at its best")
                    let last=NightPlanner.partedAtNight(others) { $0.best.park }.last.first?.id
                    VStack(spacing:0) {
                        ForEach(others) { row in
                            if row.id==last { ListedLastHeading() }
                            self.row(row.best,closure:ranking.closures[row.id],lowered:row.id==ranking.loweredByClosure)
                            if row.id != others.last?.id { Divider().overlay(palette.rule) }
                        }
                    }
                }
                notes(ranking)
            }
        }
    }
    @ViewBuilder private func notes(_ ranking:BestNightsInReach)->some View {
        Group {
            if ranking.inReach>ranking.total { Text("Ranked from the \(ranking.total) places with the darkest skies nearest your starting point, of \(ranking.inReach) in reach.") }
            else if ranking.total>ranking.rows.count { Text("The \(ranking.rows.count) best of \(ranking.total) places in reach.") }
            // A closure moves a place down without changing its score. Where a higher number stands below a lower
            // one, its own row says why (`loweredByClosure`); otherwise it is said here.
            if ranking.loweredByClosure == nil, ranking.rows.contains(where:{ ranking.closures[$0.id] != nil }) { Text(BestNightsInReach.closureNote) }
            // What the rows' words ("usual clouds", "Moon and darkness only", "early look") rest on, only
            // where a row shows it, in the shared note (`UsualCloudsNote.plain`).
            if let note=UsualCloudsNote.plain(ranking.rows.map(\.best)) { Text(note) }
        }.font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
    }
    /// The place and its night beside the score; at accessibility sizes the score goes underneath, as
    /// the trip planner's stays do, so a long name keeps the width.
    /// `lowered`: this place scores higher than one above it, and its closure is why it stands here: said beside it.
    private func row(_ night:Night,closure:String?,lowered:Bool)->some View {
        let park=night.park
        let words=VStack(alignment:.leading,spacing:4) {
            Text(park.shortName).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink).multilineTextAlignment(.leading)
            // The night, then what it rests on in the hero's words ("Thu, Nov 5, usual clouds"; the
            // hero says "Excellent, usual clouds"), so one screen says it one way. The note below explains them.
            Text(night.score.withBasis(park.dayLabel(night.id))).font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.leading)
            AccessLabels(lines:AccessLine.lines(park,closure:closure))
            if lowered { Text(BestNightsInReach.closureNote).font(.caption).foregroundStyle(palette.muted).multilineTextAlignment(.leading) }
            AccessNoteLabel(park:park,alignment:.leading)
        }.fixedSize(horizontal:false,vertical:true)
        let score=HStack(alignment:.firstTextBaseline,spacing:6) {
            Text("\(night.score.value)").scoreNumeral(.title,accent:palette.accent)
            Text(night.score.band.label).font(.caption).foregroundStyle(palette.muted)
        }
        return NavigationLink { ParkDetailView(park:park,initialDate:night.id).onAppear { ReviewPrompt.noteNightViewed(score:night.score.value) } } label:{
            Group {
                if typeSize.isAccessibilitySize { VStack(alignment:.leading,spacing:6) { words; score } }
                else { HStack(alignment:.firstTextBaseline,spacing:12) { words; Spacer(minLength:8); score } }
            }.padding(.vertical,12).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(BestNightsInReach.spoken(night,closure:closure,lowered:lowered))
        .accessibilityHint("Opens that night at the park.")
        .accessibilityAddTraits(.isButton)
        .parkRowActions(park) { saveFailed=true }
    }
    /// Each place's next 30 nights, worked out off the main thread first (`prepareNights`), then
    /// scored as every other screen scores them, so the numbers match the park pages exactly. Abroad a
    /// radius can hold hundreds of places: a shortlist is ranked (`PlanModel.shortlist`). The result
    /// is kept by its key in the model, so coming back to the page shows it at once.
    private func rank(_ key:String) async {
        guard key != "loading" else { return }
        if let kept=model.bestNightsKept, kept.key==key { ranking=kept.ranking; return }
        try? await Task.sleep(for:.milliseconds(150))
        guard !Task.isCancelled else { return }
        let all=model.placesInReach().places
        let pool=model.shortlist(all)
        await model.prepareNights(pool,count:NightPlanner.horizon)
        guard !Task.isCancelled else { return }
        let months=pool.map { model.nights($0,from:model.tonight($0),count:NightPlanner.horizon) }
        let closed=Dictionary(pool.compactMap { park in model.closure(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
        let result=BestNightsInReach.make(months,closures:closed,inReach:all.count)
        // The shower's line arrives with the answer, never a moment later, moving the list under it.
        await model.prepareShower()
        guard !Task.isCancelled else { return }
        model.bestNightsKept=(key,result)
        // The first answer simply appears; a later one (a new radius or day) moves on the shared spring.
        withAnimation(reduceMotion || ranking == nil ? nil : NyxMotion.spring) { ranking=result }
    }
}
/// "The best night", one place's best night as a hero, on Best nights and in the trip planner alike:
/// one row of small capitals over the place, the night, the numeral, then the band and what it rests on
/// as a quiet line under it (never a second heading). A closure sits directly under the score, on a
/// dark scrim (`ClosureLabel`). A tap opens that night; a long press is the park row's menu
/// (`parkRowActions`), as every place standing in a list has. A park that closes every night is never called
/// the best night (`BestNightsInReach.isRecommended`).
struct BestNightHero: View {
    @Environment(\.nyx) private var palette
    @Environment(\.parkInSheet) private var inSheet
    @MotionReduced private var reduceMotion: Bool
    /// The numeral, scaling with Dynamic Type but never past the screen.
    @ScaledMetric(relativeTo:.largeTitle) private var heroSize=96.0
    let night: Night
    let closure: String?
    /// Where none stands, the park's danger alert (`PlanModel.danger`), in the closure's place.
    var danger: String?=nil
    /// Why its closures are not known, where they are not (`PlanModel.uncheckedNote`).
    var unchecked: String?=nil
    /// Why this night (the trip planner's reason), under the closure.
    var reason: String?=nil
    /// The words over it, where the night is one to recommend. A meteor shower's page says "The night to go": its night may
    /// score a little below the place's best (`ShowerPlan.Row.whyThisNight`).
    var title: LocalizedStringKey="The best night"
    /// What a meteor shower brings that night, a line each, in `ShowerPlan`'s words: the rate, the best moment and why
    /// this night, on the shower's own page.
    var meteors: [String]=[]
    /// What VoiceOver says in place of `spoken`: the shower's page has the one sentence every device says (`Row.spoken`).
    var spokenAs: String?=nil
    /// A save from the menu could not be stored.
    let failed: ()->Void
    var body: some View {
        let park=night.park
        NavigationLink { ParkDetailView(park:park,initialDate:night.id).environment(\.parkInSheet,inSheet).onAppear { ReviewPrompt.noteNightViewed(score:night.score.value) } } label:{
            VStack(spacing:10) {
                if BestNightsInReach.isRecommended(night) { Eyebrow(text:title,meta:true) }
                Text(park.shortName).font(.system(.title,design:.serif)).multilineTextAlignment(.center).foregroundStyle(palette.ink)
                Text(park.dayLabel(night.id)).font(.subheadline).foregroundStyle(palette.muted)
                Text("\(night.score.value)").scoreNumeral(size:min(heroSize,150),accent:palette.accent)
                    .contentTransition(.counting(Double(night.score.value),reduced:reduceMotion))
                Text(night.bandWithBasis).font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                // A closure or danger alert stands at the score; that closures are not checked never parts the score from its meteors.
                AccessLabels(lines:AccessLine.lines(park,closure:closure,danger:danger,unchecked:meteors.isEmpty ? unchecked : nil),prominence:.hero)
                if !meteors.isEmpty {
                    VStack(spacing:4) {
                        ForEach(Array(meteors.enumerated()),id:\.offset) { index,line in
                            Text(line).font(index==0 ? .body.weight(.medium) : .subheadline).foregroundStyle(index==0 ? palette.ink : palette.muted)
                        }
                    }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                    if closure == nil, danger == nil, let unchecked { AccessLabels(lines:[.unchecked(unchecked)],prominence:.hero) }
                }
                if let reason { Text(reason).font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true) }
                AccessNoteLabel(park:park,alignment:.center)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
        // One label of sentences: combined, the lines about getting in ended in ".," ("Park closes at night., Closure alert").
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(spokenAs ?? Self.spoken(night,closure:closure,danger:danger,unchecked:unchecked,reason:reason))
        .accessibilityAddTraits(BestNightsInReach.isRecommended(night) ? .isButton : [.isButton,.isHeader])
        .accessibilityHint("Opens that night at the park.")
        .parkRowActions(park,failed:failed)
    }
    /// What VoiceOver says for it, in the order it is drawn.
    static func spoken(_ night:Night,closure:String?,danger:String?=nil,unchecked:String?=nil,reason:String?=nil)->String {
        let park=night.park
        var parts=BestNightsInReach.isRecommended(night) ? [String(localized:"The best night")] : []
        parts+=[park.shortName,park.dayLabel(night.id),String(localized:"\(night.score.value), \(night.bandWithBasis)")]
        parts+=AccessLine.lines(park,closure:closure,danger:danger,unchecked:unchecked).map(\.spoken)
        if let reason { parts.append(reason) }
        if let note=park.accessNote { parts.append(String(localized:"Getting there: \(note)")) }
        return Phrase.sentences(parts)
    }
}
#Preview("The best night") {
    let m=PlanModel()
    if let p=m.home { NavigationStack { BestNightHero(night:m.night(p),closure:nil) {}.padding(24) }.environment(m).background(.black).preferredColorScheme(.dark) }
}
#Preview("The best night • a park that closes at night") {
    let m=PlanModel()
    if let p=m.park("whsa") { NavigationStack { BestNightHero(night:m.night(p),closure:nil) {}.padding(24) }.environment(m).background(.black).preferredColorScheme(.dark) }
}
#Preview("The best night • a meteor shower's too, closures not checked") {
    let m=PlanModel()
    if let p=m.home, let row=NightPlanner(forecasts:[:]).nextShower(among:[p],now:Date(timeIntervalSince1970:1_797_192_000))?.rows.first {
        let plan=NightPlanner(forecasts:[:]).nextShower(among:[p],now:Date(timeIntervalSince1970:1_797_192_000))
        NavigationStack { VStack(spacing:20) { BestNightHero(night:row.night,closure:nil,unchecked:MissingInput.unchecked(busy:false)) {}; if let plan { ShowerRowLink(plan:plan,row:row,led:true) } }.padding(24) }.environment(m).background(.black).preferredColorScheme(.dark)
    }
}
#Preview("The best night • closure, reason, AX5") {
    let m=PlanModel()
    if let p=m.home {
        NavigationStack { ScrollView { BestNightHero(night:m.night(p),closure:"Keys View Road closed at night",reason:"Moon-free through all of true darkness") {}.padding(24) } }
            .environment(m).background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
    }
}
#Preview("The best night • danger") {
    let m=PlanModel()
    if let p=m.home { NavigationStack { BestNightHero(night:m.night(p),closure:nil,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.",reason:"Moon-free through all of true darkness") {}.padding(24) }.environment(m).background(.black).preferredColorScheme(.dark) }
}
#Preview("The best night • danger, AX5") {
    let m=PlanModel()
    if let p=m.home {
        NavigationStack { ScrollView { BestNightHero(night:m.night(p),closure:nil,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.") {}.padding(24) } }
            .environment(m).background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
    }
}
#Preview("Best nights") { NavigationStack { BestNightsView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Best nights • short and wide",traits:.landscapeLeft) { NavigationStack { BestNightsView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Best nights AX5") { NavigationStack { BestNightsView() }.environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
