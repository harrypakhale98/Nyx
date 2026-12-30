import SwiftUI
import Accessibility

/// The nights a constellation already holds, so a night just recorded can arrive as a star while
/// everything else stays still. In memory only: `known` is seeded with every star the first time
/// the constellation reads the journal after launch, so a cold launch never animates old stars. A
/// star arrives only when exactly one night is new (`ReviewPrompt.isJournalMoment`); an import of
/// many, a store loading or a deletion change `known` silently. The arrival waits in `pending`
/// until the constellation is in front of the person: a night kept from field mode, or before the
/// Journal was first opened, arrives on the next Journal visit (`expect`, from the watcher behind
/// the tabs), not unseen behind them.
@MainActor enum ConstellationArrivals {
    static var known: Set<String>?
    static var pending: String?
    struct Step: Equatable, Sendable { let known: Set<String>; let arriving: String? }
    /// Pure: what `ids` mean after `known`.
    nonisolated static func step(known: Set<String>?, ids: Set<String>) -> Step {
        guard let known else { return Step(known:ids,arriving:nil) }
        let new=ids.subtracting(known)
        guard new.count==1, ReviewPrompt.isJournalMoment(old:known.count,new:ids.count) else { return Step(known:ids,arriving:nil) }
        return Step(known:ids,arriving:new.first)
    }
    /// The journal as it is now. A new arrival replaces one still waiting; a waiting star whose
    /// night was deleted is forgotten.
    static func note(_ ids: Set<String>) {
        let step=step(known:known,ids:ids)
        known=step.known
        if let arriving=step.arriving { pending=arriving }
        else if let waiting=pending, !ids.contains(waiting) { pending=nil }
    }
    /// A night just recorded, seen by the watcher behind the tabs: it waits to arrive, unless the
    /// constellation already holds it (it saw the night itself, and may have drawn it).
    static func expect(_ id: String) {
        if known?.contains(id) != true { pending=id }
    }
    /// The star to arrive among `ids`, if any, without changing anything (read while drawing).
    static func waiting(in ids: Set<String>) -> String? {
        if let pending, ids.contains(pending) { return pending }
        return step(known:known,ids:ids).arriving
    }
    /// The star is drawn: it no longer waits.
    static func landed(_ id: String) {
        if pending==id { pending=nil }
        known?.insert(id)
    }
}


extension ConstellationLayout {
    /// The layout as a sky map: your stars, one figure per season (oldest first), and the places
    /// around as faint background stars (`SkyMap.background`).
    func content(parks: [Park]) -> SkyMapContent {
        let names=Dictionary(parks.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        let stars=stars.map { star in
            let park=names[star.night.parkID]
            let date=park?.dateLabel(star.night.date) ?? star.night.date.formatted(date:.long,time:.omitted)
            return SkyMapContent.Star(id:star.id.uuidString,point:star.point,brightness:star.brightness,
                                      label:String(localized:"\(park?.shortName ?? ""), \(date). Observed Bortle \(star.night.observedBortle)."))
        }
        return SkyMapContent(stars:stars,figures:seasons.map { season in lines.filter { $0.season==season }.map { ($0.from,$0.to) } },
                             frame:frame,background:SkyMap.background(parks,in:frame))
    }
    /// What VoiceOver hears for the map. On the lower 48's map the faint stars are the national parks
    /// there (`SkyMap.background` draws only the curated parks on it); on any other map, the parks and
    /// dark-sky places around. `unavailable`: the journal could not be opened, so no night is shown.
    func summary(unavailable: Bool = false) -> String {
        guard onLower48 else {
            if unavailable { return String(localized:"Your constellation. A map of the parks and dark-sky places near you, drawn as faint stars. Your journal could not be opened, so your nights are not shown.") }
            guard !stars.isEmpty else { return String(localized:"Your constellation. A map of the parks and dark-sky places near you, drawn as faint stars. Your first night will be your first star.") }
            return String(localized:"Your constellation: \(stars.count) nights at \(Set(stars.map(\.night.parkID)).count) places across \(seasons.count) seasons, each a star at its true place on the map.")
        }
        if unavailable { return String(localized:"Your constellation. A map of the national parks in the lower 48 states, drawn as faint stars. Your journal could not be opened, so your nights are not shown.") }
        guard !stars.isEmpty else { return String(localized:"Your constellation. A map of the national parks in the lower 48 states, drawn as faint stars. Your first night will be your first star.") }
        let parks=Set(stars.map(\.night.parkID)).count
        return String(localized:"Your constellation: \(stars.count) nights at \(parks) parks across \(seasons.count) seasons, each a star at its park on a map of the lower 48 states.")
    }
}
extension PlanModel {
    /// Every place a map can draw or a journal entry can name: the curated parks, the rest of the
    /// world catalogue, and saved spots, each once.
    var mapPlaces: [Park] { SkyMap.merged(parks:parks,catalog:catalog,spots:spots) }
    /// Where maps centre without a choice: the starting point, and its country.
    var mapOrigin: GeoPoint? { origin.map { GeoPoint(latitude:$0.latitude,longitude:$0.longitude) } }
    var mapOriginCountry: String? { homePlace?.countryCode ?? home?.countryCode }
    /// The journal's map before its first night: the starting point's own US area, or around it.
    var emptyConstellationFrame: MapFrame {
        let region=SkyMap.defaultRegion(origin:mapOrigin,countryCode:mapOriginCountry)
        return SkyMap.frame(region,origin:mapOrigin,radiusMeters:max(radiusMeters,400_000))
    }
}
/// The journal's header: your constellation, and the skies you have seen.
struct YourSkyPanel: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @Environment(\.horizontalSizeClass) private var sizeClass
    let nights: [LoggedNight]
    /// A line above it, where the year's recap opens the page (`JournalView.recapCard`).
    var rule=false
    /// Records a first night, offered inside the empty constellation beside its promise.
    var record: (()->Void)? = nil
    let open: (UUID)->Void
    /// The star arriving, kept here so its landing redraws the panel.
    @State private var arrival: String?
    @State private var onScreen=false
    /// Field mode covering this window (never another iPad window's) holds the star until it closes.
    @State private var fieldOpen=false
    var body: some View {
        let places=model.mapPlaces
        let layout=ConstellationLayout(nights:nights,parks:places,empty:model.emptyConstellationFrame)
        // A journal that could not open is not an empty one: no promise of a first star.
        let unavailable=nights.isEmpty && model.journalUnavailable
        let ids=Set(nights.map(\.id.uuidString))
        #if DEBUG
        // `-nyx-star-arrive 0…1`: the newest night's arrival held at that frame.
        let hold=DebugScenario.number("-nyx-star-arrive")
        let arriving=hold != nil ? nights.max { $0.date<$1.date }?.id.uuidString : arrival ?? ConstellationArrivals.waiting(in:ids)
        #else
        let hold: Double?=nil
        let arriving=arrival ?? ConstellationArrivals.waiting(in:ids)
        #endif
        // The page's first section, unless `rule`: the navigation bar is its edge, so no rule of its own.
        Panel(rule:rule) { VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.center) {
                Eyebrow(text:"Your constellation")
                Spacer(minLength:8)
                if !nights.isEmpty { ConstellationShareButton(layout:layout,year:JournalYear.year(.now,zone:.current)) }
            }
            SkyMapView(content:layout.content(parks:places),summary:layout.summary(unavailable:unavailable),
                       arriving:arriving,arrivalHold:hold,arrivalPaused:!onScreen || fieldOpen,drawInMemory:"journal",
                       onSelect:{ id in if let night=nights.first(where:{ $0.id.uuidString==id }) { open(night.id) } },
                       onArrived:{ id in arrived(id) })
                // On a phone, once there are nights, the map is a header, not the page: held low enough
                // that the first entries show on the first screen. Empty, it is the promise and keeps its size.
                .frame(maxHeight:sizeClass == .compact && !nights.isEmpty ? 172 : nil).frame(maxWidth:.infinity)
            if unavailable {
                Text("Your stars are drawn from your journal, which could not be opened.").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            } else if nights.isEmpty {
                Text("Your first night will be your first star").font(.system(.title3,design:.serif)).fixedSize(horizontal:false,vertical:true)
                Text("Each night you record shines at its park on this map of the sky. Nights in the same season join into a figure of their own. Every entry stays on this iPhone.").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                // The promise and the way to keep it, together.
                if let record { Button("Record a night",action:record).secondaryAction().padding(.top,4) }
            } else {
                Text("Brighter stars mark darker skies. Each season's nights join into a figure. Tap a star to open its night.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                Divider().overlay(palette.rule)
                // The US national parks as a collection: shown once one is logged, or from a starting point in the US or its territories.
                let seen=SkiesSeen(nights:nights,parks:model.parks)
                if !seen.parks.isEmpty || HomeRegion.isUS(model.mapOriginCountry ?? "US") { SkiesSeenSection(seen:seen) }
            }
        } }
        .onAppear { fieldOpen=FieldPresenter.isOpen(in:commands?.windowScene); onScreen=true; catchArrival(ids) }
        .onDisappear { onScreen=false }
        .onChange(of:ids) { _,ids in catchArrival(ids) }
        .onReceive(NotificationCenter.default.publisher(for:FieldPresenter.changed)) { _ in fieldOpen=FieldPresenter.isOpen(in:commands?.windowScene) }
    }
    private func catchArrival(_ ids: Set<String>) {
        ConstellationArrivals.note(ids)
        arrival=ConstellationArrivals.waiting(in:ids)
    }
    /// Drawn: VoiceOver hears it once, quietly, after whatever it is already saying.
    private func arrived(_ id: String) {
        ConstellationArrivals.landed(id)
        arrival=nil
        let park=nights.first { $0.id.uuidString==id }.flatMap { night in model.park(night.parkID)?.shortName ?? model.mapPlaces.first { $0.id==night.parkID }?.shortName }
        var text=AttributedString(park.map { String(localized:"A new star at \($0).") } ?? String(localized:"A new star."))
        text.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(text).post()
    }
}
/// "7 of 63 national park skies", and where you saw your darkest sky in each. A count, not a game.
struct SkiesSeenSection: View {
    @Environment(\.nyx) private var palette
    let seen: SkiesSeen
    @State private var expanded=DebugScenario.state=="skies"
    var body: some View {
        DisclosureGroup(isExpanded:$expanded) {
            VStack(alignment:.leading,spacing:12) {
                ForEach(seen.parks) { place in
                    ViewThatFits(in:.horizontal) {
                        HStack(alignment:.firstTextBaseline) { Text(place.name).font(.subheadline); Spacer(minLength:8); detail(place) }
                        VStack(alignment:.leading,spacing:2) { Text(place.name).font(.subheadline); detail(place) }
                    }
                    .accessibilityElement(children:.combine)
                }
                Text("Bortle as you observed it: the darkest of your nights there.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            }.padding(.top,10)
        } label:{
            Label { Text(seen.line).font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true) } icon:{ Image(systemName:"mountain.2").foregroundStyle(palette.ink).accessibilityHidden(true) }
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        }.tint(palette.ink)
    }
    private func detail(_ place:SkiesSeen.Place)->some View {
        Text(String(localized:"Bortle \(place.darkestBortle) · \(place.nights) nights"))
            .font(.caption.monospacedDigit()).foregroundStyle(palette.muted)
    }
}
/// The constellation as fixed-size artwork for sharing: "My sky, 2026".
struct ConstellationCard: View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    let layout: ConstellationLayout
    let title: String
    var body: some View {
        let ids=Set(layout.stars.map(\.night.parkID)), parks=ids.count
        // "national parks" only while every star is at one; a dark-sky place or a spot makes them "places".
        let allNationalParks=ids.allSatisfy { model.park($0)?.kind == .nationalPark }
        ZStack {
            Color.black
            Starfield(seed:"my-sky",twinkle:0)
            VStack(alignment:.leading,spacing:18) {
                Text("NYX").font(.caption).tracking(7).foregroundStyle(palette.muted)
                Text(title).font(.system(size:40,weight:.light,design:.serif)).foregroundStyle(palette.ink)
                SkyMapCanvas(content:layout.content(parks:model.mapPlaces)).frame(width:500,height:500*layout.frame.aspect)
                Text(allNationalParks ? String(localized:"\(layout.stars.count) nights under the stars at \(parks) national parks") : String(localized:"\(layout.stars.count) nights under the stars at \(parks) places"))
                    .font(.system(.title3,design:.serif)).foregroundStyle(palette.ink)
                Text("Each star is a night at its place. Brighter stars, darker skies.").font(.caption).foregroundStyle(palette.muted)
            }.padding(40)
        }.frame(width:580,height:560)
            .environment(\.colorScheme,.dark).dynamicTypeSize(.large)
            .accessibilityElement(children:.ignore).accessibilityLabel(layout.summary())
    }
}
extension ConstellationLayout {
    /// Changes whenever a star moves, brightens or changes night, so a share image is redrawn after an edit.
    var signature: String { stars.map { "\($0.id)\($0.night.date.timeIntervalSince1970),\($0.point.x),\($0.point.y),\($0.brightness)" }.joined(separator:"|") }
}
struct ConstellationShareButton: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let layout: ConstellationLayout
    let year: Int
    @State private var image: Image?
    private var title: String {
        let years=Set(layout.stars.map(\.night.year))
        guard let low=years.min(), let high=years.max(), low != high else { return String(localized:"My sky, \(JournalYear.label(years.first ?? year))") }
        return String(localized:"My sky, \(JournalYear.label(low))–\(JournalYear.label(high))")
    }
    var body: some View {
        Group {
            if let image { ShareLink(item:image,preview:SharePreview(title,image:image)) { Label("Share",systemImage:"square.and.arrow.up").labelStyle(.iconOnly).frame(minWidth:44,minHeight:44,alignment:.trailing) }.accessibilityLabel("Share your constellation") }
            else { ProgressView().frame(minWidth:44,minHeight:44).accessibilityLabel("Preparing your constellation to share") }
        }
        .task(id:layout.signature) {
            // The card is drawn once, off screen: the land must be there first. It is sent in starlight,
            // as a night's card is, whatever the screen's palette.
            await WorldLandStore.shared.load()
            let card=ConstellationCard(layout:layout,title:title).environment(\.nyx,NyxPalette(nightVision:false,highContrast:false)).environment(model)
            let renderer=ImageRenderer(content:card)
            renderer.scale=max(2,displayScale)
            image=renderer.uiImage.map { Image(uiImage:$0) }
        }
    }
}

// MARK: Year under the stars

struct YearRecapView: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    let nights: [LoggedNight]
    @State private var year: Int
    @State private var reflection: String?
    @State private var reflecting=false
    /// The year's facts, worked out off the main thread (a night's sky for every night logged).
    @State private var recap: YearRecap?
    /// The year, as large as the page allows, growing with Dynamic Type up to a point.
    @ScaledMetric(relativeTo:.largeTitle) private var yearSize=84.0
    init(nights: [LoggedNight], year: Int? = nil) {
        self.nights=nights
        _year=State(initialValue:year ?? nights.map(\.year).max() ?? JournalYear.year(.now,zone:.current))
    }
    private var years: [Int] { Array(Set(nights.map(\.year))).sorted(by:>) }
    var body: some View {
        let yearNights=nights.filter { $0.year==year }
        let places=model.mapPlaces
        let layout=ConstellationLayout(nights:yearNights,parks:places)
        ScrollView { VStack(alignment:.leading,spacing:24) {
            Eyebrow(text:"Year under the stars")
            HStack(alignment:.firstTextBaseline) {
                Text(JournalYear.label(year)).font(.system(size:min(yearSize,120),weight:.light,design:.serif)).foregroundStyle(palette.ink).kerning(2)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Spacer(minLength:8)
                if years.count>1 {
                    Menu { Picker("Year",selection:$year) { ForEach(years,id:\.self) { Text(JournalYear.label($0)).tag($0) } } } label:{
                        // The year itself stands beside it, so the control says only what it changes, with every menu's chevrons.
                        HStack(spacing:4) { Text("Year"); Image(systemName:"chevron.up.chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true) }
                            .font(.subheadline).foregroundStyle(palette.ink).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }
                        .accessibilityLabel("Choose a year").accessibilityValue(JournalYear.label(year))
                }
            }
            if let recap, recap.year==year { facts(recap,layout:layout,places:places) }
            else { ConstellationLoader().frame(maxWidth:.infinity) }
        }.padding(NyxMetrics.pagePadding).readableColumn() }
        .defaultScrollAnchor(DebugScenario.isEnabled("bottom") ? .bottom : .top)
        .background(NightBackground()).navigationTitle("Year under the stars").navigationBarTitleDisplayMode(.inline)
        // Again for a night logged while the page is open.
        .task(id:[year,nights.count]) {
            let yearNights=nights.filter { $0.year==year }
            // A year left mid-reflection never finished its own reset.
            reflection=nil; reflecting=false
            let asked=year, all=nights, parks=model.mapPlaces
            let made=await Task.detached(priority:.userInitiated) { YearRecap(year:asked,nights:all,parks:parks) }.value
            guard !Task.isCancelled else { return }
            recap=made
            guard made.nights>0, OnDeviceGuide.speaksYourLanguage, DebugScenario.screen == nil else { return }
            reflecting=true
            let text=await OnDeviceGuide.yearReflection(facts:made.facts,notes:yearNights.map(\.notes).filter { !$0.isEmpty })
            // Another year chosen meanwhile: its own task writes, never this one.
            guard !Task.isCancelled else { return }
            reflection=text
            reflecting=false
        }
    }
    /// Everything below the year: the figures, the darkest sky, the phases met, the constellation, the words.
    @ViewBuilder private func facts(_ recap:YearRecap,layout:ConstellationLayout,places:[Park])->some View {
        stats(recap)
        if let darkest=recap.darkest, let park=model.park(darkest.parkID) {
            Panel { HStack(alignment:.center,spacing:18) {
                MoonView(geometry:AstronomyEngine().moon(for:model.night(park,on:darkest.date)).geometry).frame(width:56,height:56)
                VStack(alignment:.leading,spacing:4) {
                    Eyebrow(text:"Your darkest sky")
                    Text(darkest.parkName).font(.system(.title2,design:.serif)).fixedSize(horizontal:false,vertical:true)
                    Text("\(darkest.dateLabel) · Bortle \(darkest.bortle), as you saw it").font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                }
            }.accessibilityElement(children:.combine) }
        }
        Panel { VStack(alignment:.leading,spacing:14) {
            Text("The Moon's phases you met").font(.system(.title3,design:.serif)).fixedSize(horizontal:false,vertical:true)
            MoonPhaseRow(met:recap.phases)
            Text(String(localized:"\(recap.phases.count) of 8 · the phases you met are lit")).font(.subheadline).foregroundStyle(palette.muted)
        } }
        if let event=recap.event {
            Label { Text(event).fixedSize(horizontal:false,vertical:true) } icon:{ SkyGlyph(.meteors,color:palette.accent).frame(width:16,height:16) }.font(.subheadline)
        }
        if !layout.stars.isEmpty { Panel { VStack(alignment:.leading,spacing:12) { Eyebrow(text:"This year's constellation"); SkyMapView(content:layout.content(parks:places),summary:layout.summary()) } } }
        // The words are the on-device model's reflection. Without one, the template would only say again,
        // sentence by sentence, the figures, darkest sky, phases and event above, so the page ends on them;
        // the template stays what the share card speaks (`RecapCard`) and what an empty year says.
        if reflecting || reflection != nil || recap.nights == 0 {
            VStack(alignment:.leading,spacing:10) {
                Eyebrow(text:"In a few words")
                if reflecting { ConstellationLoader().frame(maxWidth:.infinity) }
                else {
                    Text(reflection ?? recap.template).font(.system(.body,design:.serif)).lineSpacing(6).fixedSize(horizontal:false,vertical:true)
                    Text(reflection == nil ? String(localized:"From your journal, on this iPhone.") : String(localized:"Written on this iPhone from your journal. The figures above are the facts.")).font(.caption).foregroundStyle(palette.muted)
                }
            }
        }
        if recap.nights>0 { RecapShareButton(recap:recap,layout:layout) }
    }
    @ViewBuilder private func stats(_ recap:YearRecap)->some View {
        let tiles=[(recap.nights,String(localized:"Nights out")),(recap.parkNames.count,recap.allNationalParks ? String(localized:"Parks") : String(localized:"Places")),(recap.newParkNames.count,String(localized:"New to you"))]
        ViewThatFits(in:.horizontal) {
            HStack(spacing:12) { ForEach(tiles,id:\.1) { tile($0.0,$0.1) } }
            VStack(spacing:12) { ForEach(tiles,id:\.1) { tile($0.0,$0.1) } }
        }
    }
    private func tile(_ value:Int,_ label:String)->some View {
        VStack(spacing:4) {
            Text("\(value)").font(.system(.largeTitle,design:.serif,weight:ScoreNumeral.weight)).foregroundStyle(palette.ink).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(palette.ink).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity).padding(.vertical,16).nyxCard(radius:NyxMetrics.rowRadius,fill:palette.panel)
            .accessibilityElement(children:.combine)
    }
}
/// The eight phases in a row: lit where you were out under that phase, a faint outline where not.
struct MoonPhaseRow: View {
    @Environment(\.nyx) private var palette
    let met: Set<Int>
    var body: some View {
        HStack(spacing:0) {
            ForEach(0..<8,id:\.self) { index in
                let fraction=YearRecap.phaseFraction(index), moon=MoonPhase(fraction:fraction)
                VStack(spacing:6) {
                    ZStack {
                        Circle().stroke(palette.line,lineWidth:0.6)
                        MoonDisc(illumination:moon.illumination,waxing:moon.waxing).opacity(met.contains(index) ? 1 : 0.18)
                    }.frame(maxWidth:30,maxHeight:30)
                    // A new moon met is as dark as one missed; the starlight mark says which you saw.
                    Circle().fill(palette.ink).frame(width:4,height:4).opacity(met.contains(index) ? 1 : 0)
                }.frame(maxWidth:.infinity)
            }
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Self.spoken(met))
        .accessibilityIgnoresInvertColors()
    }
    /// The phases met, in their order, listed as the language lists names ("、" in Japanese).
    static func spoken(_ met:Set<Int>)->String {
        String(localized:"Phases met: \(Phrase.list((0..<8).filter(met.contains).map { MoonPhase(fraction:YearRecap.phaseFraction($0)).name }))")
    }
}
struct RecapCard: View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    let recap: YearRecap
    let layout: ConstellationLayout
    var body: some View {
        ZStack {
            Color.black
            Starfield(seed:"recap-\(recap.year)",twinkle:0)
            VStack(alignment:.leading,spacing:16) {
                Text("Nyx · Year under the stars").textCase(Lettering.spaced ? .uppercase : nil).font(.caption).tracking(4).foregroundStyle(palette.muted)
                Text(String(recap.year)).font(.system(size:80,weight:.light,design:.serif)).foregroundStyle(palette.ink)
                HStack(spacing:28) {
                    figure(recap.nights,String(localized:"nights out"))
                    // "parks" only while every night was at a national park, as the recap's own tiles say.
                    figure(recap.parkNames.count,recap.allNationalParks ? String(localized:"parks") : String(localized:"places"))
                    figure(recap.phases.count,String(localized:"Moon phases"))
                }
                SkyMapCanvas(content:layout.content(parks:model.mapPlaces)).frame(width:500,height:500*layout.frame.aspect)
                if let darkest=recap.darkest { Text("Darkest sky: \(darkest.parkName), Bortle \(darkest.bortle)").font(.system(.title3,design:.serif)).foregroundStyle(palette.ink) }
            }.padding(40)
        }.frame(width:580,height:720)
            .environment(\.colorScheme,.dark).dynamicTypeSize(.large)
            .accessibilityElement(children:.ignore).accessibilityLabel(recap.template)
    }
    private func figure(_ value:Int,_ label:String)->some View {
        VStack(alignment:.leading,spacing:2) { Text("\(value)").font(.system(size:34,weight:.light,design:.serif)).foregroundStyle(palette.ink); Text(label).font(.caption).foregroundStyle(palette.muted) }
    }
}
struct RecapShareButton: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let recap: YearRecap
    let layout: ConstellationLayout
    @State private var image: Image?
    var body: some View {
        Group {
            if let image { ShareLink(item:image,preview:SharePreview(String(localized:"My year under the stars, \(String(recap.year))"),image:image)) { Label("Share your year",systemImage:"square.and.arrow.up") } }
            else { ProgressView().accessibilityLabel("Preparing your year to share") }
        }.secondaryAction()
        .task(id:"\(recap.year)-\(recap.nights)-\(recap.darkest?.parkID ?? "")-\(recap.darkest?.bortle ?? 0)-\(recap.parkNames.joined())-\(layout.signature)") {
            await WorldLandStore.shared.load()
            let card=RecapCard(recap:recap,layout:layout).environment(\.nyx,NyxPalette(nightVision:false,highContrast:false)).environment(model)
            let renderer=ImageRenderer(content:card)
            renderer.scale=max(2,displayScale)
            image=renderer.uiImage.map { Image(uiImage:$0) }
        }
    }
}

#if DEBUG
/// Illustrative nights for the `constellation` and `recap` scenarios: a lived-in year across the West.
enum DebugJournal {
    static func nights(now: Date = .now) -> [LoggedNight] {
        let calendar=JournalYear.calendar(.current), year=calendar.component(.year,from:now)
        func at(_ month:Int,_ day:Int,_ yearOffset:Int=0)->Date { calendar.date(from:DateComponents(year:year+yearOffset,month:month,day:day,hour:22)) ?? now }
        let rows:[(Date,String,Int,Int)]=[ // date, park, observed Bortle, score
            (at(11,14,-1),"jotr",3,72),(at(1,24),"deva",2,81),(at(2,18),"jotr",3,77),(at(2,20),"deva",2,88),
            (at(5,16),"brca",2,84),(at(5,18),"grba",1,90),(at(7,22),"grba",1,94),(at(7,24),"arch",2,86),(at(8,12),"grba",1,92),
            (at(8,15),"cany",2,89),(at(9,19),"grca",2,80),(at(9,20),"brca",2,85),
        ]
        return rows.enumerated().map { i,row in LoggedNight(id:UUID(uuidString:String(format:"00000000-0000-0000-0000-%012d",i)) ?? UUID(),date:row.0,parkID:row.1,observedBortle:row.2,score:row.3,notes:i==6 ? "The Milky Way cast a faint shadow on the trail." : "") }
    }
}
#endif
