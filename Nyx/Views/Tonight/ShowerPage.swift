import SwiftUI

/// "Where, and on which night, for the next good meteor shower?" (`ShowerPlanner`): the best place in reach and its
/// night, the shower across that night, then every other place with a night worth going out for. Opened from Plan's
/// best nights, a park's What's up, Tonight's line and a calendar night. `ShowerPlan` ranks and words all of it; this page lays it out.
struct ShowerPage: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    /// Inside a sheet's park page: the park pages opened from here keep that sheet's bar.
    @Environment(\.parkInSheet) private var inSheet
    /// A shower's code, for a page about that one rather than the next (a park's What's up on a night months away).
    var only:String?=nil
    /// The park whose page this was opened from: marked in the list, or told why it is not there.
    var from:Park?=nil
    /// `from`'s own answer, where the ranking does not weigh it (outside the radius).
    @State private var own:ShowerPlan?
    @State private var saveFailed=false
    @State private var choosing=false
    @State private var explaining=false
    @State private var width=0.0
    private var short:Bool { verticalSize == .compact }
    private var wide:Bool { WideLayout.columns(width:width,largeText:typeSize.isAccessibilitySize,compactHeight:short)==2 }
    /// Whether this is the next shower's page, however it was asked for: a park page may not know yet which is next.
    private var isNext:Bool { only==nil || model.showerInReach()?.plan.shower.code==only }
    private var found:ShowerInReach? { DebugScenario.state=="loading" ? nil : model.showerInReach(only:only,from:from) }
    var body: some View {
        let found=found
        ScrollView {
            Group {
                if let found, let best=found.plan.rows.first {
                    if wide {
                        // The answer and its night in the first column, up to iPhone Duo's fold; the other places beside them.
                        FoldColumns(narrow:.trailing,narrowMax:420,spacing:NyxMetrics.columnGap) {
                            VStack(alignment:.leading,spacing:26) { heading(found.plan); hero(best); notesBelow(found.plan); night(best) }.frame(maxWidth:.infinity,alignment:.leading)
                            VStack(alignment:.leading,spacing:26) { cameFrom(found); laterOne; others(found); startingPoint }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    } else {
                        VStack(alignment:.leading,spacing:26) {
                            // Which shower first at every size: the rate under the score is a rate of nothing without it.
                            heading(found.plan); hero(best); notesBelow(found.plan)
                            night(best); cameFrom(found); laterOne; others(found); startingPoint
                        }
                    }
                } else if let found { nothing(found) }
                else {
                    // Gone at once when the answer lands, as Best nights' is.
                    ConstellationLoader(caption:"Ranking the nights in reach").frame(maxWidth:.infinity,minHeight:320).transition(.identity)
                }
            }
            .padding(.horizontal,NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).padding(.top,wide && short ? 8 : NyxMetrics.pagePadding)
            .readableColumn(wide && found?.plan.rows.isEmpty == false ? WideLayout.twoColumnMaximum : WideLayout.readableWidth)
        }
        .measuringWidth($width)
        .foldSource()
        .restsDecorationWhileScrolling()
        .defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) } ?? (DebugScenario.isEnabled("bottom") ? .bottom : .top))
        .background(NightBackground(seed:"shower",park:found?.plan.rows.first?.park,night:found?.plan.rows.first?.night.id))
        .navigationTitle(isNext ? ShowerPlan.title : found?.plan.shower.localizedName ?? ShowerPlan.title).navigationBarTitleDisplayMode(.inline)
        .modifier(StartingPointSheets(choosing:$choosing,explaining:$explaining))
        .parkSaveAlert(isPresented:$saveFailed,journalUnavailable:model.journalUnavailable)
        .task(id:model.rankingKey) {
            await model.followShower(only:only,from:from,later:true)
        }
        // The place it was opened from, where the ranking leaves it out.
        .task(id:ownKey) {
            guard let from, let plan=model.showerInReach(only:only,from:from)?.plan, plan.row(for:from.id)==nil, plan.miss(for:from.id)==nil else { own=nil; return }
            own=await model.shower(plan.shower.code,at:from)
        }
        // As Best nights: a refresh that is due, and the parks' closures, which rank as well as show.
        .task {
            if DebugScenario.screen == nil { await model.refreshForecasts(watching:from.map { [$0] } ?? []) }
            await model.refreshParkUpdates([])
        }
    }
    private var ownKey:String { "\(from?.id ?? "")-\(model.showerInReach(only:only,from:from)?.key ?? "")" }

    // MARK: The answer

    private func heading(_ plan:ShowerPlan)->some View {
        // Centred, over a centred answer.
        VStack(spacing:6) {
            Text(plan.headline).font(.system(.title2,design:.serif)).foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader)
            if !scoreFirst { notes(plan) }
            // As Best nights says it, before a starting point is chosen.
            if !model.startChosen { Text("An example until you choose where you start from.").font(.caption.weight(.medium)).foregroundStyle(palette.ink) }
        }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity)
    }
    /// At the largest text and in a short window the notes stand under the answer, so the score is on the first screen.
    private var scoreFirst:Bool { typeSize.isAccessibilitySize || short }
    private func notes(_ plan:ShowerPlan)->some View { ForEach(plan.notes,id:\.self) { Text($0).font(.subheadline).foregroundStyle(palette.muted) } }
    @ViewBuilder private func notesBelow(_ plan:ShowerPlan)->some View {
        if scoreFirst, !plan.notes.isEmpty { VStack(spacing:6) { notes(plan) }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity) }
    }
    private func hero(_ row:ShowerPlan.Row)->some View {
        let marked=row.id==from?.id, unchecked=model.uncheckedNote(row.park)
        let spoken=(BestNightsInReach.isRecommended(row.night) ? [Self.nightToGo] : [])+[row.spoken(inList:false,unchecked:unchecked)]+(marked ? [Self.cameFrom] : [])
        return VStack(spacing:10) {
            BestNightHero(night:row.night,closure:row.closure,danger:row.danger,unchecked:unchecked,title:"The night to go",meteors:Self.lines(row),spokenAs:Phrase.sentences(spoken)) { saveFailed=true }
            if marked { cameFromLabel.frame(maxWidth:.infinity).accessibilityHidden(true) }
        }
    }
    /// Not "The best night": with more meteors to come, a night may lead here that scores a little below the place's best.
    private static var nightToGo:String { String(localized:"The night to go",comment:"Small heading over the place, date and score Nyx recommends for watching a meteor shower. Never \"the best night\": another night there may score a little higher.") }
    /// Under the score: the rate, the best moment, and why this night where another scores higher.
    static func lines(_ row:ShowerPlan.Row)->[String] { [row.rateInFull,row.bestMoment() ?? "",row.whyThisNight ?? ""].filter { !$0.isEmpty } }
    private func night(_ row:ShowerPlan.Row)->some View { Panel { ShowerSky(row:row) } }

    // MARK: The other places

    private static var cameFrom:String { String(localized:"The place you were viewing",comment:"Beside one place in the list for the next meteor shower: the park or dark-sky place whose page the person opened this list from.") }
    private var cameFromLabel:some View {
        Label { Text(Self.cameFrom) } icon:{ Image(systemName:"arrow.turn.up.left").imageScale(.small).accessibilityHidden(true) }
            .font(.caption.weight(.medium)).foregroundStyle(palette.ink).labelStyle(.titleAndIcon)
    }
    /// The rows the page lists under the hero, as many as Best nights does.
    private func listed(_ plan:ShowerPlan)->[ShowerPlan.Row] { Array(plan.rows.prefix(BestNightsInReach.rowLimit).dropFirst()) }
    /// Why the place the page was opened from is not among those ranked: too far, or, from a US start with only US places
    /// in range, not a national park (`TonightReach.candidates`). Nil where it is ranked.
    static func unranked(_ park:Park,by model:PlanModel)->String? {
        if model.placesInReach().places.contains(where:{ $0.id==park.id }) { return nil }
        return model.isWithinRadius(park) ? String(localized:"Only national parks are ranked from this starting point.",comment:"Under the dark-sky place the person came from, on the page for the next meteor shower: it is within their radius, but from a starting point in the US with only US places in range Nyx ranks national parks alone.")
            : String(localized:"Outside your radius, so not ranked here.",comment:"Under the park the person came from, on the page for the next meteor shower: it lies outside the distance they chose. The radius is the straight-line distance set in Nyx.")
    }
    /// The park the page was opened from, where it stands in neither the hero nor the list: its own night further
    /// down the ranking or outside the radius, or why it has none (`ShowerPlan.miss`).
    @ViewBuilder private func cameFrom(_ found:ShowerInReach)->some View {
        let plan=found.plan
        // Nor where the answer itself names it, as the place that comes nearest (`ShowerPlan.nearest`).
        if let from, plan.rows.first?.id != from.id, !(plan.state == .nowhere && plan.misses.first?.park.id==from.id), !listed(plan).contains(where:{ $0.id==from.id }) {
            let own=own.flatMap { $0.coming.isSame(as:plan.coming) ? $0 : nil }
            if let row=plan.row(for:from.id) ?? own?.rows.first {
                VStack(alignment:.leading,spacing:4) {
                    Eyebrow(text:"The place you were viewing")
                    self.row(row)
                    if let why=Self.unranked(from,by:model) { Text(why).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                }
            } else if let miss=plan.miss(for:from.id) ?? own?.misses.first {
                VStack(alignment:.leading,spacing:8) {
                    Eyebrow(text:"The place you were viewing")
                    Text(from.shortName).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink)
                    // The answer above gives its own nearest place's reason: where this one's is the same, its rate alone is news.
                    let same=plan.state == .nowhere && plan.misses.first?.reason==miss.reason && miss.shower.best != nil
                    Text(same ? WhatsUp.rateText(miss.shower.hourlyRate) : miss.sentence()).font(.subheadline).foregroundStyle(palette.muted)
                        .accessibilityLabel(same ? ShowerPlan.spokenRate(miss.shower.hourlyRate) : miss.sentence(spoken:true))
                }.fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    /// "The next one to go out for": the first later shower with somewhere to go, where this one has nowhere (`ShowerPlanner.later`).
    /// One row, as the other places' are, under its shower's name: the answer to this page's own question, never a second hero.
    @ViewBuilder private var laterOne:some View {
        if isNext, let later=model.laterShower, let row=later.recommended {
            VStack(alignment:.leading,spacing:4) {
                Eyebrow(text:"The next one to go out for")
                self.row(row,shower:later.shower.localizedName)
            }
        }
    }
    @ViewBuilder private func others(_ found:ShowerInReach)->some View {
        let plan=found.plan, others=listed(plan)
        VStack(alignment:.leading,spacing:12) {
            if !others.isEmpty {
                Eyebrow(text:"Other places")
                let last=NightPlanner.partedAtNight(others) { $0.park }.last.first?.id
                VStack(spacing:0) {
                    ForEach(others) { row in
                        if row.id==last { ListedLastHeading() }
                        self.row(row)
                        if row.id != others.last?.id { Divider().overlay(palette.rule) }
                    }
                }
            }
            Group {
                if found.inReach>found.weighed { Text("Ranked from the \(found.weighed) places with the darkest skies nearest your starting point, of \(found.inReach) in reach.") }
                else if plan.rows.count>BestNightsInReach.rowLimit { Text("The \(BestNightsInReach.rowLimit) best of \(found.weighed) places in reach.") }
                if let note=plan.leftOutNote { Text(note) }
                if let note=plan.closureNote { Text(note) }
                if let note=UsualCloudsNote.plain(plan.rows.prefix(BestNightsInReach.rowLimit).map(\.night)) { Text(note) }
            }.font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        }
    }
    /// As Best nights' rows, with the rate in plain words under the night: amber and the large numeral are the score's.
    /// `shower`: its name over the place, for a row about another shower than the page's, whose date then carries a year where it needs one.
    private func row(_ row:ShowerPlan.Row,shower:String?=nil)->some View {
        let park=row.park, night=row.night, marked=park.id==from?.id && listedInPage(row)
        // A place named alone is an answer, not a list's row: it says a danger alert, closures not checked, and why not a higher night.
        let inList=shower==nil, unchecked=inList ? nil : model.uncheckedNote(park)
        let words=VStack(alignment:.leading,spacing:4) {
            if let shower { Text(shower).font(.subheadline.weight(.medium)).foregroundStyle(palette.ink) }
            Text(park.shortName).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink)
            Text(night.score.withBasis(shower==nil ? park.dayLabel(night.id) : ShowerPlanner.day(night.id,style:park.nightStyle(),now:model.present))).font(.subheadline).foregroundStyle(palette.muted)
            Text(row.rate).font(.subheadline).foregroundStyle(palette.ink)
            if !inList, let why=row.whyThisNight { Text(why).font(.caption).foregroundStyle(palette.muted) }
            if marked { cameFromLabel }
            AccessLabels(lines:row.access(inList:inList,unchecked:unchecked))
            if row.lowered { Text(BestNightsInReach.closureNote).font(.caption).foregroundStyle(palette.muted) }
            AccessNoteLabel(park:park,alignment:.leading)
        }.multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
        let score=HStack(alignment:.firstTextBaseline,spacing:6) {
            Text("\(night.score.value)").scoreNumeral(.title,accent:palette.accent)
            Text(night.score.band.label).font(.caption).foregroundStyle(palette.muted)
        }
        return NavigationLink { ParkDetailView(park:park,initialDate:night.id).environment(\.parkInSheet,inSheet).onAppear { ReviewPrompt.noteNightViewed(score:night.score.value) } } label:{
            Group {
                if typeSize.isAccessibilitySize { VStack(alignment:.leading,spacing:6) { words; score } }
                else { HStack(alignment:.firstTextBaseline,spacing:12) { words; Spacer(minLength:8); score } }
            }.padding(.vertical,12).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Phrase.sentences((shower.map { [$0] } ?? [])+[row.spoken(inList:inList,unchecked:unchecked)]+(marked ? [Self.cameFrom] : [])))
        .accessibilityHint("Opens that night at the park.")
        .accessibilityInputLabels([Text(verbatim:park.shortName)]+(shower.map { [Text(verbatim:$0)] } ?? []))
        .accessibilityAddTraits(.isButton)
        .parkRowActions(park) { saveFailed=true }
    }
    /// Under its own heading the row needs no second mark.
    private func listedInPage(_ row:ShowerPlan.Row)->Bool { found.map { listed($0.plan).contains { $0.id==row.id } } ?? false }

    // MARK: Nowhere to send anyone

    private var meteor:AnyView { AnyView(SkyGlyph(.meteors,color:palette.ink)) }
    /// No shower near, or none that shows well from any place in reach: said calmly, with what comes next.
    @ViewBuilder private func nothing(_ found:ShowerInReach)->some View {
        let plan=found.plan
        VStack(alignment:.leading,spacing:26) {
            Group {
                if plan.state == .quiet { CalmState(symbol:"moon.stars",mark:meteor,title:"A quiet stretch of sky",message:"\(plan.message() ?? "")") }
                else if found.inReach==0 { CalmState(symbol:"moon.stars",title:"A little farther from here",message:"No parks or dark-sky places fall inside this radius. Widen it or choose a different starting point.") }
                else { CalmState(symbol:"moon.stars",mark:meteor,title:"\(plan.headline)",message:"\(plan.nearest() ?? "")") }
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(found.inReach==0 && plan.state == .nowhere ? String(localized:"No parks or dark-sky places fall inside this radius. Widen it or choose a different starting point.") : plan.message(spoken:true) ?? "")
            // The page's answer, so the headings rotor stops here before the later shower's.
            .accessibilityAddTraits(.isHeader)
            if plan.state == .nowhere { cameFrom(found) }
            laterOne
            // In a quiet stretch too: a later shower's place rests on it, and it must stay where a new radius leaves none.
            startingPoint
        }
    }
    private var startingPoint:some View {
        StartingPointPanel(heading:true,choose:{ choosing=true },nearMe:{ StartingPointSheets.nearMe(model) { explaining=true } })
    }
}
/// Best nights' one line on the next meteor shower, under its answer: which shower and when, the best place in reach
/// with its score, the rate in plain words, and what stands about getting in. Where the answer above is that very place and
/// night (`led`), only what the shower adds; where nowhere in reach shows it well, why. Opens the Shower page.
struct ShowerRowLink: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.subheadline) private var glyphSize=18.0
    let plan:ShowerPlan
    /// The plan's first place, nil where there is none to go to.
    let row:ShowerPlan.Row?
    var led=false
    /// Why the row's closures are not known, where the answer above is another place (`PlanModel.uncheckedNote`).
    var unchecked:String?=nil
    /// What every way into the page says it does.
    static var hint:Text { Text("Opens the best places in reach for this shower.",comment:"VoiceOver hint on a line about a meteor shower that opens a page of places to watch it from.") }
    private var title:String { if led, let row { row.meteorLine } else { plan.headline } }
    private var spoken:String {
        guard let row else { return plan.message(spoken:true) ?? plan.headline }
        return led ? Phrase.ended(row.spokenMeteorLine) : Phrase.sentences([plan.headline,row.spoken(inList:false,unchecked:unchecked)])
    }
    var body: some View {
        NavigationLink { ShowerPage() } label:{
            HStack(alignment:.center,spacing:12) {
                if !typeSize.isAccessibilitySize { SkyGlyph(.meteors,color:palette.accent).frame(width:glyphSize,height:glyphSize).accessibilityHidden(true) }
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                    if let row, !led {
                        ViewThatFits(in:.horizontal) {
                            Text("\(row.placeAndScore) · \(row.rate)")
                            VStack(alignment:.leading,spacing:2) { Text(row.placeAndScore); Text(row.rate) }
                        }.font(.caption).foregroundStyle(palette.muted)
                        AccessLabels(lines:row.access(inList:false,unchecked:unchecked))
                    } else if row == nil, let nearest=plan.nearest() {
                        Text(nearest).font(.caption).foregroundStyle(palette.muted)
                    }
                }.multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:8)
                Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted).accessibilityHidden(true)
            }.padding(.vertical,10).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).hoverEffect(.highlight)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(spoken)
        .accessibilityInputLabels([Text(plan.shower.localizedName),Text(ShowerPlan.title)])
        .accessibilityHint(Self.hint)
        .accessibilityAddTraits(.isButton)
    }
}
#if DEBUG
/// The page with the clock held at one moment, from one starting town.
@MainActor private func previewModel(_ day:Double,from town:String="Las Vegas, NV")->PlanModel {
    let model=PlanModel()
    model.prepareCatalog()
    if let place=StartingPlaces.named(town) { model.choose(place) }
    model.pinClock(Date(timeIntervalSince1970:day)); model.presentOverride=Date(timeIntervalSince1970:day)
    return model
}
private struct ShowerPreview: View {
    let model:PlanModel
    var from:String?=nil
    var body: some View { NavigationStack { ShowerPage(from:from.flatMap { model.park($0) }) }.environment(model).preferredColorScheme(.dark) }
}
#Preview("Shower • Geminids tonight") { ShowerPreview(model:previewModel(1_797_192_000)) }
#Preview("Shower • past the forecast, Quadrantids vary") { ShowerPreview(model:previewModel(1_798_920_000,from:"London")) }
#Preview("Shower • opened from a park") { ShowerPreview(model:previewModel(1_797_192_000),from:"zion") }
#Preview("Shower • opened from a park outside the radius") { ShowerPreview(model:previewModel(1_797_192_000),from:"acad") }
#Preview("Shower • another night scores higher") { ShowerPreview(model:previewModel(1_817_928_000)) }
#Preview("Shower • quiet") { ShowerPreview(model:previewModel(1_803_153_600)) }
#Preview("Shower • nowhere, a bright Moon") { ShowerPreview(model:previewModel(1_808_337_600)) }
#Preview("Shower • only a park that closes at night") { ShowerPreview(model:previewModel(1_797_192_000,from:"Las Cruces, NM")) }
#Preview("Shower • a closure and a danger alert") {
    let model=previewModel(1_797_192_000)
    for (id,title,category) in [("deva","Badwater Road closed","Park Closure"),("grca","Extreme cold","Danger")] {
        model.enrichments[id]=ParkEnrichment(updated:.now,alerts:[ParkAlert(id:"preview",title:title,description:"",category:category)],programs:[],description:nil)
    }
    return ShowerPreview(model:model)
}
#Preview("Shower • AX5") { ShowerPreview(model:previewModel(1_797_192_000)).dynamicTypeSize(.accessibility5) }
#Preview("Shower • Reduce Motion") { ShowerPreview(model:previewModel(1_797_192_000)).environment(\.nyxReduceMotion,true) }
#Preview("Shower • night vision") { ShowerPreview(model:previewModel(1_797_192_000)).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)) }
#Preview("Shower • short and wide",traits:.landscapeLeft) { ShowerPreview(model:previewModel(1_797_192_000)) }
#Preview("Shower • loading") { NavigationStack { ShowerPage() }.environment(PlanModel()).preferredColorScheme(.dark) }
#endif
