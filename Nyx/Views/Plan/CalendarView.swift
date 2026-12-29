import SwiftData
import SwiftUI

struct NightCell: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    @MotionReduced private var reduceMotion: Bool
    let night:Night
    var highlighted:Bool=false
    /// What the ring means, for VoiceOver: "In the best stretch" or "In the darkest moon stretch".
    var stretchName:String?=nil
    var isTonight:Bool=false
    /// A night that has passed: its date alone, dimmed, with no dot, ring or score.
    var isPast:Bool=false
    /// A visible lunar eclipse or a notable shower's peak; at most one per night.
    var marker:WhatsUp.Events.Marker?=nil
    /// Larger on a wide iPad, where the month has the room.
    var scale=1.0
    /// The night shown beside the month on a wide iPad.
    var selected=false
    /// Whether the ring has drawn in: false until the month first settles after launch, then the
    /// ring traces itself from 0 to 1 on the shared spring after `ringDelay` (the landing beat).
    /// Under Reduce Motion every ring is simply there, together.
    var ringDrawn=true
    var ringDelay=0.0
    /// The score line's height, held open on a past night so its date lines up with the rest of the week.
    @ScaledMetric(relativeTo:.caption2) private var scoreLine=13.33
    var body:some View {
        VStack(spacing:5) {
            Text("\(night.park.calendar.component(.day,from:night.id))").font((scale>1 ? Font.callout : Font.caption).monospacedDigit().weight(isTonight ? .bold : .regular))
                .foregroundStyle(isTonight ? palette.accent : isPast ? palette.muted : palette.ink)
                // Past nights are dimmer; without colour, a line through the date says so.
                .strikethrough(access.differentiate && isPast,color:palette.muted)
                // In the line's descent, under the digits: lower, it would almost meet a best stretch's ring below.
                .overlay(alignment:.bottom) { if isTonight { Capsule().fill(palette.accent).frame(width:12,height:2).offset(y:2) } }
                // The night's event beside its date: a reason to go that is not part of the score.
                .overlay(alignment:.topTrailing) { if let marker { SkyGlyph(SkyGlyph.Kind(marker.glyph),color:palette.ink.opacity(isPast ? palette.legible(0.5) : 1)).frame(width:12,height:12).offset(x:15,y:-3) } }
            Canvas { context,size in
                let center=CGPoint(x:size.width/2,y:size.height/2),radius=Self.radius(score:night.score.value)*scale
                // A past night is its date alone: it can no longer be chosen, and a row of grey dots read
                // as half a month of nights still to plan.
                if isPast { return }
                let mark=NightMark.mark(night,differentiate:access.differentiate)
                mark.draw(in:&context,center:center,radius:radius,fill:night.basis.fill,color:palette.accent,fillOpacity:palette.markOpacity(score:night.score.value),stroke:palette.stroke)
            }.frame(height:28*scale)
            // The ring and its soft halo (the stretch glows a little, like a dark sky does), behind the dot.
            .background { if highlighted && !isPast { StretchRing(scale:scale,drawn:ringDrawn).animation(reduceMotion ? nil : NyxMotion.spring.delay(ringDelay),value:ringDrawn) } }
            .accessibilityHidden(true)
            // Space, not hidden text: a hidden placeholder stretched the date's text frame over the whole cell.
            if isPast { Color.clear.frame(height:scoreLine) }
            // As tall as the score line, so an overcast night's date sits on its row; the score stays
            // beside the cloud, so a ringed stretch never hides the numbers it was chosen by. The number
            // alone is centred, under its date and dot, and the cloud hangs off its leading side.
            else if Self.overcast(night) {
                Text("\(night.score.value)").monospacedDigit().fontWeight(.medium)
                    .overlay(alignment:.leading) { Image(systemName:"cloud.fill").imageScale(.small).alignmentGuide(.leading) { $0[.trailing]+2 } }
                    .font(.caption2).foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.8).frame(height:scoreLine)
            }
            // Medium weight: at 11 pt the thin diagonals of a regular "7" fade into the sky.
            else { Text("\(night.score.value)").font(.caption2.monospacedDigit().weight(.medium)).foregroundStyle(palette.muted) }
        }.frame(maxWidth:.infinity,minHeight:78*scale)
            .background { if selected { RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).fill(palette.ink.opacity(palette.nightVision ? 0.05 : 0.1)).overlay(RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).stroke(palette.ink.opacity(palette.legible(0.45)),lineWidth:0.8*palette.stroke)) } }
            .contentShape(.hoverEffect,RoundedRectangle(cornerRadius:NyxMetrics.chipRadius)).contentShape(Rectangle())
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(spoken)
    }
    /// Size follows the score on a curve, so a 95 night reads clearly larger than a 70. The key draws by it too.
    nonisolated static func radius(score:Int)->Double { 1.5+8*pow(Double(score)/100,1.5) }
    /// Mostly covered: the night wears a cloud beside its score.
    nonisolated static func overcast(_ night:Night)->Bool { (night.cloudCover ?? 0)>75 }
    private var spoken:String {
        // As sentences, so a date that ends in a period ("Sa. 31. Okt.") takes no second one.
        if isPast { return Phrase.sentences([night.park.dayLabel(night.id),String(localized:"Past night")]) }
        var parts=[isTonight ? String(localized:"Tonight, \(night.park.dayLabel(night.id))") : night.park.dayLabel(night.id),
                   String(localized:"\(night.score.value), \(night.score.band.label)")]
        parts+=night.standaloneBasisLabels
        if let cloud=night.cloudCover { parts.append(String(localized:"Clouds \(Int(cloud.rounded())) percent")) }
        if highlighted, let stretchName { parts.append(stretchName) }
        if let marker { parts.append(marker.name) }
        return Phrase.sentences(parts)
    }
}
/// The ring around a night of the best stretch, and its soft halo: behind the dot, in the month and in its key.
struct StretchRing: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    var scale=1.0
    var drawn=true
    var body: some View {
        ZStack {
            Circle().fill(palette.accent.opacity(0.22*access.glow)).frame(width:18*scale,height:18*scale).blur(radius:5*scale)
                .opacity(drawn ? 1 : 0)
            Circle().trim(from:0,to:drawn ? 1 : 0).stroke(palette.accent.opacity(palette.legible(0.65)),lineWidth:0.7*palette.stroke)
                .rotationEffect(.degrees(-90)).frame(width:25*scale,height:25*scale)
        }
    }
}
/// The long-press preview: one night at a glance. The system gives a preview only the room above its menu and
/// cuts a taller one on every side (a 53 read as "3" at AX5, 2026-12-19), so its words stop growing at the first
/// accessibility size; one tap opens the score's breakdown at the reader's own size, and the night's
/// own page has the hours of true darkness.
struct NightPeek: View {
    let night:Night
    var isTonight=false
    /// The night's eclipse or shower peak, when it has one.
    var event:WhatsUp.Item?=nil
    /// The park's closure (`PlanModel.closure`): the peek's menu offers "I'm going" too.
    var closure:String?=nil
    /// Where none stands, its danger alert (`PlanModel.danger`).
    var danger:String?=nil
    /// Where a marked shower shows best in reach, when that is not this place and night (`ShowerPlan.recommended`).
    var shower:ShowerPlan.Row?=nil
    var body:some View {
        NightPeekCard(night:night,isTonight:isTonight,event:event,closure:closure,danger:danger,shower:shower).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
/// The peek's card, its own view so that its sizes follow the peek's limit on text size.
private struct NightPeekCard: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.largeTitle) private var scoreSize=44.0
    let night:Night
    let isTonight:Bool
    let event:WhatsUp.Item?
    let closure:String?
    let danger:String?
    let shower:ShowerPlan.Row?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            // At accessibility sizes the score goes under the Moon and the date, so none squeezes another.
            if typeSize.isAccessibilitySize {
                VStack(alignment:.leading,spacing:10) { HStack(alignment:.center,spacing:16) { moon; date }; score(.leading) }
            } else {
                HStack(alignment:.center,spacing:16) { moon; date; Spacer(minLength:12); score(.trailing) }
            }
            if night.sky.darkHours==0 { Text(SkyConditions.noDarknessMessage(tonight:isTonight)).font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true) }
            else { Text("True darkness \(night.park.time(night.sky.darkStart)) – \(night.park.time(night.sky.darkEnd))").font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true) }
            Text(Sentences.join([night.basisCaption(typical:true) ?? night.cloudCover.map { String(localized:"Clouds \(Int($0.rounded()))% on average") } ?? "",night.smokeSentence(tonight:isTonight) ?? ""])).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            AccessLabels(lines:AccessLine.lines(night.park,closure:closure,danger:danger))
            if let event {
                Divider().overlay(palette.rule)
                HStack(alignment:.top,spacing:12) {
                    SkyGlyph(item:event.kind,color:palette.accent).frame(width:18,height:18)
                    VStack(alignment:.leading,spacing:3) {
                        Text([event.title,event.value].compactMap { $0 }.joined(separator:" · ")).font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                        Text(event.detail).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                        if let shower {
                            Text("Best in reach: \(String(localized:"\(shower.placeAndScore) · \(shower.rate)"))",comment:"In a calendar night's preview, under a meteor shower: the best place within the person's radius to watch it. The value is a phrase such as \"Big Bend, 91 · 60–130 an hour\", or \"Big Bend, 91 on Sun, Dec 13 · 60–130 an hour\".").font(.caption).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true).padding(.top,3)
                            AccessLabels(lines:shower.access(inList:false))
                        }
                    }
                }
            }
        }.padding(20).frame(width:typeSize.isAccessibilitySize ? 380 : 320).background(palette.panel)
    }
    private var moon:some View { MoonView(geometry:AstronomyEngine().moon(for:night).geometry).frame(width:56,height:56) }
    private var date:some View {
        VStack(alignment:.leading,spacing:4) {
            Text(night.park.dayLabel(night.id)).font(.headline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
            Text(night.sky.moon.name).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func score(_ alignment:HorizontalAlignment)->some View {
        VStack(alignment:alignment,spacing:2) {
            Text("\(night.score.value)").scoreNumeral(size:min(scoreSize,72),accent:palette.accent)
            // The band; what the score rests on is the line below, in full.
            Text(night.score.band.label).bandWord(.footnote,ink:palette.muted)
        }
    }
}
/// A marked night's way to the Shower page.
struct ShowerRoute: Hashable {
    let only:String?
    let from:Park
    let name:String
    /// The page's own title, on the menu and in the actions rotor.
    var title:String { only == nil ? ShowerPlan.title : name }
}
/// The month's showers worked out as `key` changes, and the page one opens.
private struct ShowerDestination: ViewModifier {
    @Binding var route:ShowerRoute?
    let key:String
    let prepare:()async->Void
    func body(content:Content)->some View {
        content.task(id:key) { await prepare() }
            .navigationDestination(item:$route) { ShowerPage(only:$0.only,from:$0.from) }
    }
}
/// The same way for VoiceOver and Voice Control, where a night has one.
private struct ShowerAction: ViewModifier {
    let route:ShowerRoute?
    let open:(ShowerRoute)->Void
    func body(content:Content)->some View {
        content.accessibilityActions { if let route { Button(route.title) { open(route) } } }
    }
}
struct CalendarView: View {
    /// Plan's switch between one park and My free nights, pinned under the bar. It sits inside the month so the inspector's column never runs beneath it.
    var bar:AnyView?=nil
    @Environment(PlanModel.self) private var model
    /// This window's commands, which carry its calendar requests.
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @Environment(\.nyx) private var palette
    @MotionReduced private var reduceMotion: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.nyxAccess) private var access
    /// Kept for the window, so switching Plan to "Nights I can go" and back returns to this park.
    @SceneStorage("planPark") private var parkID=""
    @Query(sort:\SavedPark.savedAt,order:.reverse) private var saved:[SavedPark]
    /// The key to the marks, open while the person reads it.
    @State private var legendShown=DebugScenario.isEnabled("legend")
    @State private var monthOffset=0
    @State private var chosen:Night?
    #if DEBUG
    @State private var debugSheetOpened=false
    #endif
    @State private var peeking=false
    /// The Shower page opened from a marked night's menu.
    @State private var showerPage:ShowerRoute?
    /// A night being added to Calendar from its context menu (no calendar permission: the system editor).
    @State private var calendarNight:Night?
    /// A night that has begun, opened in "Record a night" from its menu or VoiceOver action.
    @State private var recording:JournalPrefill?
    /// "I'm going" from a night's menu: the in-context reminders explainer the first time (as
    /// `GoingButton` asks), and the note when four nights are already kept.
    @AppStorage("notificationsEnabled") private var notificationsEnabled=false
    @State private var goingExplainer=false
    @State private var goingFull=false
    @State private var goingChanged=0
    /// The weeks of tonight's month already past, open under "Past nights".
    @State private var pastShown=false
    /// Each page's natural height by month offset, and the pager's height: the page in view's, so a
    /// month folded to the nights still ahead is not held open to a full month's height.
    @State private var pageHeights:[Int:Double]=[:]
    @State private var pagerHeight:Double?
    /// The pager's page in view, as a slot: -1 the month before, 0 the current month, 1 the month
    /// after. Once a slide settles the month becomes current and the pager returns to slot 0, which
    /// then draws that same month, so the window of three pages moves without a visible jump.
    @State private var position:Int?=0
    /// Months whose nights (and the stretch around them) are worked out, so a page can be drawn
    /// without computing on the main thread; until then it shows skeleton cells.
    @State private var prepared:Set<String>=[]
    /// Months whose rings have drawn in since launch (`MonthLanding`).
    @State private var landed:Set<String>=MonthLanding.seen
    /// The way the last month change went: the ringed nights light one after another in that
    /// direction (later nights first when going back a month).
    @State private var forward=true
    /// One light tick as the last ringed night lights.
    @State private var ringsLit=0
    /// The night in the inspector on a wide iPad; tonight (or the month's first night) until one is
    /// chosen. Kept for the window, like its park.
    @SceneStorage("planNight") private var focusedID:Date?
    /// Whether the breakdown stands beside the month where there is room; closing it is remembered.
    @SceneStorage("planInspector") private var inspectorWanted=true
    /// The breakdown in a trailing inspector, right now.
    @State private var inspector=false
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The month's own width (an open inspector is not part of it).
    @State private var width=0.0
    /// The pager's own width: a change (the inspector opening, an iPad window resized) rebuilds it on
    /// the current month, since a paging scroll view keeps its old offset in points.
    @State private var pagerWidth=0
    /// One page's exact width: the pager's own, measured. Beside an inspector `containerRelativeFrame`
    /// is at times handed the window's width instead, and the pager keeps the offset it centred on that
    /// wider content, showing the end of this month and most of the next.
    @State private var pageWidth=0.0
    /// The screen's whole height, bars included: on a short one (667 pt) the gaps tighten so the
    /// month's first weeks clear the tab bar.
    @State private var screenHeight=0.0
    private var short:Bool { screenHeight>0 && screenHeight<720 }
    @Environment(\.verticalSizeClass) private var verticalSize
    /// A short, wide window (an iPhone in landscape): the park and its stretch beside the month, so more than one
    /// week of nights shows between the bars. A window wide enough for the inspector keeps its one large month.
    private var beside:Bool { verticalSize == .compact && WideLayout.columns(width:width,largeText:typeSize.isAccessibilitySize,compactHeight:true)==2 }
    private var measure:Double { beside ? WideLayout.twoColumnMaximum : wide ? 760 : WideLayout.readableWidth }
    /// The park whose closure line keeps its place for this visit, because no park update was here when its month opened
    /// (`PlanModel.awaitsClosure`): a closure that arrives late takes the place held for it and the nights never move.
    @State private var lineHeldFor:String?
    /// The park whose update has been asked for and has had its answer, or none.
    @State private var askedFor:String?
    /// The window's place; the starting park only once the place is known not to be there. A place
    /// abroad restored with the window waits for the world catalogue (`waiting`) rather than
    /// showing the starting park's month first.
    /// Before a park is chosen here: the park saved most recently (someone who just saved a park opens
    /// its month, not the starting park's), else the starting park.
    private var park:Park? { model.park(parkID) ?? (waiting ? nil : saved.lazy.compactMap { model.park($0.parkID) }.first ?? model.home) }
    private var waiting:Bool { model.awaitsCatalog(parkID) }
    /// A wide iPad window shows the chosen night's breakdown in a trailing inspector beside a larger
    /// month, and a tap chooses the night; otherwise a tap opens the breakdown in a sheet.
    private var wide:Bool { inspector }
    /// Room for the inspector (`WideLayout.inspector`), whether or not it is open.
    private var inspectorRoom:Bool { WideLayout.inspector(width:width,open:inspector,regular:sizeClass == .regular,largeText:typeSize.isAccessibilitySize) }
    /// Everything one month's page draws, worked out once per render.
    private struct Month {
        let date:Date
        let nights:[Night]
        let lead:Int
        let tonight:Date
        let stretch:Stretch
        let inWindow:Set<Date>
    }
    private func month(_ park:Park)->Month { month(park,offset:monthOffset) }
    private func month(_ park:Park,offset:Int)->Month {
        let base=Self.baseMonth(park,tonight:model.tonight(park))
        let month=park.calendar.date(byAdding:.month,value:offset,to:base) ?? base
        let count=park.calendar.range(of:.day,in:.month,for:month)?.count ?? 30
        let nights=model.nights(park,from:month,count:count)
        let lead=(park.calendar.component(.weekday,from:month)-park.calendar.firstWeekday+7)%7
        let tonight=park.evening(model.tonight(park))
        // The stretch may reach into the neighbouring months: a new moon on the 1st still gets five nights.
        let found=Self.stretch(model.nights(park,from:park.date(month,addingDays:-4),count:count+38),month:nights,after:tonight)
        return Month(date:month,nights:nights,lead:lead,tonight:tonight,stretch:found,inWindow:found.inMonth ? Set(found.nights.map(\.id)) : [])
    }
    private func focused(_ data:Month)->Night? {
        MonthPager.focus(data.nights.map(\.id),chosen:focusedID,tonight:data.tonight).flatMap { id in data.nights.first { $0.id==id } }
    }
    /// The current month and the neighbouring pages ready to draw, each worked out once per render
    /// and shared by the grid, the month bar and the ring's panel.
    private func pages(_ park:Park)->(current:Month,others:[Int:Month]) {
        let current=month(park)
        guard paging, !typeSize.isAccessibilitySize else { return (current,[:]) }
        var others:[Int:Month]=[:]
        for offset in [monthOffset-1,monthOffset+1] where ready(park,offset) { others[offset]=month(park,offset:offset) }
        return (current,others)
    }
    /// In three parts, each with a type of its own (`ownType`): the month, what keeps it up to date, and what opens over it.
    var body: some View { opening(keeping(page.ownType()).ownType()) }
    private var page: some View {
        ScrollView {
            if let park {
                let pages=pages(park), data=pages.current
                // The month bar and the ring's panel follow the page in view as soon as it is ready.
                let shown=visible(park).flatMap { pages.others[$0] } ?? data
                let apartSaid=panelBest(park,shown).flatMap { Self.apart(best:$0,from:shown.stretch,monthEnd:shown.nights.last?.id) } != nil
                Group {
                    if beside {
                        FoldColumns(narrow:.leading,narrowMax:360,spacing:NyxMetrics.columnGap) {
                            VStack(alignment:.leading,spacing:12) { heading(park).ownType(); windowPanel(park,shown).ownType(); LongViewLink(park:park); legend(shown,apartSaid:apartSaid).ownType() }
                            VStack(alignment:.leading,spacing:0) { monthBar(park,shown).ownType(); months(park,data,others:pages.others,scale:1).ownType() }
                        }
                    } else {
                        VStack(alignment:.leading,spacing:short ? 12 : 24) {
                            // The answer first (the month's darkest stretch), then the month it is ringed in: the
                            // nights you can still plan are not left under half a month already past.
                            heading(park).ownType(); windowPanel(park,shown).ownType(); monthBar(park,shown).ownType()
                            if typeSize.isAccessibilitySize { list(park,data).ownType() } else { months(park,data,others:pages.others,scale:wide && width>=640 ? 1.3 : 1).ownType() }
                            LongViewLink(park:park); legend(shown,apartSaid:apartSaid).ownType()
                        }
                    }
                }.padding(.horizontal,NyxMetrics.pagePadding).padding(.top,beside ? 8 : short ? 16 : NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).clipped().readableColumn(measure)
            } else if waiting { ConstellationLoader().frame(maxWidth:.infinity).padding(.top,80) }
        }.restsDecorationWhileScrolling().background(NightBackground(seed:park?.id ?? "nyx",park:park,veil:0.45))
            // `-nyx-legend` (DEBUG): the key open, at the foot of the page, for review captures.
            .defaultScrollAnchor(DebugScenario.isEnabled("legend") ? .bottom : nil)
            .background { Color.clear.ignoresSafeArea().onGeometryChange(for:Double.self) { $0.size.height } action:{ screenHeight=$0 } }
            // The bar (Plan's picker) as wide as the month under it, so their edges line up.
            .safeAreaBar(edge:.top,spacing:0) { if let bar { bar.readableColumn(measure) } }
            .measuringWidth($width)
            .foldSource()
    }
    /// The breakdown beside the month, and what the month asks for as the park, the page or the window changes.
    private func keeping(_ page:AnyView)->some View {
        page
            .inspector(isPresented:Binding(get:{ inspector },set:{ inspector=$0 })) {
                // The page in view, so a keyboard step across a month's edge shows its night while the page
                // slides. Only that one night is worked out here, not its month.
                if let park, let id=MonthPager.focus(MonthPager.evenings(park,tonight:model.tonight(park),offset:visible(park) ?? monthOffset),chosen:focusedID,tonight:park.evening(model.tonight(park))) {
                    aside(model.night(park,on:id))
                }
            }
            .nightBehindBars()
            .toolbar {
                if inspectorRoom {
                    ToolbarItem(placement:.topBarTrailing) {
                        Button { withAnimation(reduceMotion ? nil : NyxMotion.spring) { inspectorWanted.toggle() } } label:{
                            Label(inspector ? "Hide the breakdown" : "Show the breakdown",systemImage:"sidebar.trailing")
                        }.help(inspector ? "Hide the breakdown" : "Show the breakdown")
                        .accessibilityInputLabels([Text("Breakdown"),Text("Score breakdown")])
                    }
                }
            }
            .onChange(of:width,initial:true) { _,_ in syncInspector() }
            .onChange(of:sizeClass) { _,_ in syncInspector() }
            .onChange(of:typeSize) { _,_ in syncInspector() }
            .onChange(of:inspectorWanted) { _,_ in syncInspector() }
            .onChange(of:park.flatMap { model.awaitsClosure($0) ? $0.id : nil },initial:true) { _,waits in if let waits { lineHeldFor=waits } }
            .task(id:park?.id) { if let park { await model.refresh([park]); if !Task.isCancelled { askedFor=park.id } } }
            // The months either side, worked out off the main thread so a swipe finds them ready
            // (with the four nights before and 38 after that a month's darkest stretch looks across).
            .task(id:"\(park?.id ?? "")-\(monthOffset)") {
                guard let park else { return }
                let base=Self.baseMonth(park,tonight:model.tonight(park)), offset=monthOffset
                await model.prepareNights([park],from:{ park in park.date(park.calendar.date(byAdding:.month,value:offset-1,to:base) ?? base,addingDays:-4) },count:136)
                if !Task.isCancelled { prepared.formUnion((offset-1...offset+1).map { Self.pageKey(park,$0) }) }
            }
            // The landing beat: once a month settles, its five ringed nights draw in, once per month each launch.
            .task(id:park.map { "\($0.id)-\(monthOffset)-\(typeSize.isAccessibilitySize)" } ?? "") {
                guard let park, !typeSize.isAccessibilitySize else { return }
                let key=Self.pageKey(park,monthOffset)
                guard !landed.contains(key) else { return }
                try? await Task.sleep(for:.milliseconds(150))
                guard !Task.isCancelled else { return }
                MonthLanding.seen.insert(key); landed.insert(key)
                // The last of the ringed nights lights `ringStagger` after the one before it; the light tick
                // lands as its ring closes, the shared spring's settle later, so it is felt as the click of it.
                guard !reduceMotion else { return }
                let lit=month(park,offset:monthOffset).inWindow.count
                guard lit>0 else { return }
                try? await Task.sleep(for:.seconds(Double(lit-1)*Self.ringStagger+NyxMotion.settleDuration))
                if !Task.isCancelled { ringsLit+=1 }
            }
            .onChange(of:monthOffset) { old,new in if new != old { forward=new>old } }
            // One tick for each month that settles, never for a slide that springs back.
            .sensoryFeedback(.selection,trigger:monthOffset)
            .sensoryFeedback(.impact(weight:.light),trigger:ringsLit)
    }
    /// The links that turn the month or close its night, and the pages, sheets and alert that open over it.
    private func opening(_ page:AnyView)->some View {
        page
            .onChange(of:commands?.calendarRequest,initial:true) { _,request in if let request { show(request) } }
            // A link to Tonight followed from a page in the night sheet (an essay's "Tonight's darkest place"):
            // the sheet closes so Tonight is seen, unless something else stands above it (a journal draft).
            .onChange(of:chosen != nil,initial:true) { _,open in commands?.nightSheet=open }
            .onChange(of:commands?.tonightRequest) { _,request in if request?.closesNight == true { chosen=nil } }
            .onChange(of:commands?.closeNight) { chosen=nil }
            .modifier(ShowerDestination(route:$showerPage,key:"\(park?.id ?? "")-\(monthOffset)-\(model.rankingKey ?? "")",prepare:prepareShowers))
            .sheet(item:$calendarNight) { night in CalendarEditor(draft:CalendarDraft(night:night,closure:model.closure(night.park),danger:model.danger(night.park))) { calendarNight=nil }.ignoresSafeArea().nyxPresentation() }
            .sheet(item:$recording) { prefill in NavigationStack { JournalEditorView(prefill:prefill) }.nyxPresentation() }
            .sheet(item:$chosen,onDismiss:{peeking=false}) { night in NavigationStack { if peeking { ParkDetailView(park:night.park,initialDate:night.id).toolbar { ToolbarItem(placement:.cancellationAction) { Button(role:.close) { chosen=nil } } }.environment(\.parkInSheet,true) } else { ScoreBreakdownView(night:model.night(night.park,on:night.id),isTonight:night.id==model.tonight(night.park),actions:AnyView(sheetActions(model.night(night.park,on:night.id))),closure:model.closure(night.park),danger:model.danger(night.park)) } }.nyxPresentation()
                .onAppear { ReviewPrompt.noteNightViewed(score:night.score.value) } }
            .sheet(isPresented:$goingExplainer) { GoingExplainer { granted in notificationsEnabled=granted; Task { await GoingWatch.check(model) } }.nyxPresentation() }
            .alert("Nyx keeps watch on four nights at a time",isPresented:$goingFull) { Button("OK",role:.cancel) {} } message:{
                Text("Let one of them go first, on Tonight or on its own page.")
            }
            .sensoryFeedback(.selection,trigger:goingChanged)
            // iPad keyboard: ⌘← and ⌘→ move the chosen night, turning the month at its edges.
            .nightKeys(enabled:wide && chosen == nil) { delta in step(delta) }
            #if DEBUG
            // Review captures: `-nyx-night-sheet` opens the park's best night's breakdown, as a tap does,
            // once: not again for the park a link turns to.
            .task(id:park?.id) { if !debugSheetOpened, DebugScenario.isEnabled("night-sheet"), let park, let best=NightPlanner.best(model.nights(park,from:model.tonight(park),count:NightPlanner.horizon)) { debugSheetOpened=true; chosen=best } }
            #endif
    }
    /// The park whose month this is, as the page's title: its state and Dark Sky status above it
    /// (data, not a slogan), and the name itself the menu that changes it.
    private func heading(_ park:Park)->some View {
        heading(park,closure:model.closure(park),danger:model.danger(park))
    }
    private func heading(_ park:Park,closure:String?,danger:String?)->some View {
        VStack(alignment:.leading,spacing:6) {
            Eyebrow(text:"\(park.pageEyebrow)",meta:true)
            Menu {
                PlacePickerOptions(title:"Park",selection:Binding(get:{park.id},set:{parkID=$0}),current:park)
            } label: {
                HStack(alignment:.firstTextBaseline,spacing:10) {
                    Text(park.shortName).font(.system(typeSize.isAccessibilitySize ? .title2 : .largeTitle,design:.serif)).foregroundStyle(palette.ink).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    Image(systemName:"chevron.up.chevron.down").font(.title3).foregroundStyle(palette.muted).accessibilityHidden(true)
                    Spacer(minLength:0)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityLabel("Park")
            // With the breakdown open beside the month, which shows the line under its score, VoiceOver still hears
            // it here, before any night: a night's menu offers "I'm going".
            .accessibilityValue(inspector ? ClosureLine.sentence(for:park,closure:closure,danger:danger).map { Sentences.join([Sentences.end(park.shortName),$0]) } ?? park.shortName : park.shortName).accessibilityInputLabels([Text("Park"),Text("Choose park"),Text(park.shortName)])
            // The park's closure, else its danger alert, under its name before any night is planned, as on the next
            // six months. Once on a screen: the open breakdown says it under its score (`ScoreBreakdownView.closure`).
            if !inspector {
                AccessLabels(lines:AccessLine.lines(park,closure:closure,danger:danger),prominence:.hero,centered:false,hangs:true).padding(.vertical,4)
                if closure == nil, danger == nil, lineHeldFor==park.id || model.awaitsClosure(park) { heldLine(park) }
            }
        }
    }
    /// Room for a closure of two lines, empty while the park's alerts are asked for; if none can be had, it says
    /// that access was not checked, as every page does.
    private func heldLine(_ park:Park)->some View {
        ZStack(alignment:.topLeading) {
            ClosureLabel(" \n ",prominence:.hero,centered:false).hidden()
            if askedFor==park.id, model.awaitsClosure(park) { Text(model.alertSummary(park)).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
        }.padding(.vertical,4)
    }
    private func monthBar(_ park:Park,_ data:Month)->some View {
        HStack {
            Button { move(-1) } label:{ Image(systemName:"chevron.backward").frame(width:44,height:44) }.accessibilityLabel("Previous month").accessibilityInputLabels([Text("Previous month"),Text("Previous")])
                .hoverEffect(.highlight)
            Spacer(minLength:0)
            // The month's name carries its Audio Graph: the darkness of every night, as a tone.
            Text(park.monthLabel(data.date)).font(.system(.title2,design:.serif)).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("An audio graph of this month's nights is available.")
                // From tonight on, as the grid scores them: a night already past is never named the best.
                .nightChart { [nights=data.nights.filter { $0.id>=data.tonight },events=monthEvents(data.nights,park:park),title=String(localized:"Darkness score by night, \(park.monthLabel(data.date))")] in NightChart.nights(nights,title:title,events:events) }
            Spacer(minLength:0)
            Button { move(1) } label:{ Image(systemName:"chevron.forward").frame(width:44,height:44) }.accessibilityLabel("Next month").accessibilityInputLabels([Text("Next month"),Text("Next")])
                .hoverEffect(.highlight)
        }
    }
    /// Accessibility sizes: one night per row, starting at tonight. Nights already past fold away
    /// under one line, dimmed and without scores, as in the month grid.
    private func list(_ park:Park,_ data:Month)->some View {
        let past=data.nights.filter { $0.id<data.tonight }
        return LazyVStack(alignment:.leading,spacing:20) {
            if !past.isEmpty {
                DisclosureGroup {
                    VStack(alignment:.leading,spacing:12) { ForEach(past) { night in
                        Text(park.dayLabel(night.id)).font(.body).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                            .accessibilityLabel(Phrase.sentences([park.dayLabel(night.id),String(localized:"Past night")]))
                            .contextMenu { recordItem(night,tonight:data.tonight) }
                            .modifier(RecordableNight(night:night,enabled:recordable(night,tonight:data.tonight)) { record(night,tonight:data.tonight) })
                    } }.padding(.top,10)
                } label:{
                    // The list is the accessibility-size layout: the count on a line of its own, no dot to break.
                    VStack(alignment:.leading,spacing:2) {
                        Text("Past nights")
                        Text("\(past.count) nights").foregroundStyle(palette.muted)
                    }.font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                    .accessibilityElement(children:.combine)
                }
                .tint(palette.ink)
            }
            let ahead=data.nights.filter { $0.id>=data.tonight }, captions=Self.listCaptions(ahead)
            ForEach(ahead) { night in
            let stretch=data.inWindow.contains(night.id)
            Button { choose(night) } label:{
                VStack(alignment:.leading,spacing:8) {
                    Text(park.dayLabel(night.id)).font(.headline)
                    // The numeral in amber and the band word in ink, as everywhere a score is named (`scoreNumeral`, `bandWord`).
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text("\(night.score.value)").scoreNumeral(.title3,accent:palette.accent)
                        Text(night.score.band.label).bandWord(.title3,ink:palette.ink)
                    }
                    Text(Sentences.join([captions[night.id] ?? String(localized:"Includes cloud forecast."),night.smokeSentence() ?? ""])).font(.caption).foregroundStyle(palette.muted)
                    if let marker=model.events(night).marker(park:park) { Text(marker.name).font(.caption).foregroundStyle(palette.ink) }
                    // The stretch the panel above names, in words: the list draws no ring.
                    if stretch { Label(data.stretch.kind.spoken,systemImage:"circle.circle").font(.caption).foregroundStyle(palette.ink) }
                }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,14)
                    // The whole row answers a tap and a long press, not only its words.
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children:.ignore)
                .accessibilityLabel(Sentences.join([night.spokenSummary(.calendar(event:model.events(night).marker(park:park)?.name)),stretch ? Sentences.end(data.stretch.kind.spoken) : ""]))
                .accessibilityHint(String(localized:"Opens the score breakdown."))
                .accessibilityAction(named:"Open this night") { chosen=night;peeking=true }
                .modifier(ShowerAction(route:showerRoute(night)) { showerPage=$0 })
                .contextMenu {
                    Button("Open this night",systemImage:"arrow.up.right") { chosen=night;peeking=true }
                    Button("Why this score",systemImage:"chart.bar") { chosen=night }
                    if night.id>=data.tonight { goingItem(night); Button("Add to Calendar",systemImage:"calendar.badge.plus") { calendarNight=night }; FollowNightMenuItem(night:night) }
                    showerItem(night)
                    recordItem(night,tonight:data.tonight)
                } preview: {
                    // As on the month: the menu offers "I'm going", so its peek names the park's closure.
                    NightPeek(night:night,isTonight:night.id==data.tonight,event:model.events(night).item(park:park,sky:night.sky,isTonight:night.id==data.tonight),closure:model.closure(park),danger:model.danger(park),shower:showerBest(night)).environment(\.nyx,palette).modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red))
                }
                .modifier(RecordableNight(night:night,enabled:recordable(night,tonight:data.tonight)) { record(night,tonight:data.tonight) })
                .accessibilityInputLabels(Self.spokenNames(night))
        } }
        .accessibilityRotor(Text("Best nights"),entries:Self.bestNights(data.nights,after:data.tonight),entryID:\.id,entryLabel:\.label)
        .accessibilityRotor(Text(data.stretch.kind.title),entries:Self.rotor(data.stretch.nights.filter { data.inWindow.contains($0.id) }),entryID:\.id,entryLabel:\.label)
    }
    /// Each listed night's basis caption, in full on the first night that says it and as its short label
    /// ("No cloud forecast yet") on the nights after that would say the same words: past the forecast a
    /// month of usual-cloud nights would otherwise repeat one long sentence a dozen times down the list.
    /// A caption that changes (another new moon's month, another early look's days) is said in full again.
    /// VoiceOver reads each row's own summary (`spokenSummary`), which this leaves unchanged.
    nonisolated static func listCaptions(_ nights:[Night])->[Date:String] {
        var said=Set<String>(), captions=[Date:String]()
        for night in nights {
            guard let caption=night.basisCaption(typical:true) else { continue }
            captions[night.id]=said.insert(caption).inserted ? caption : night.basisLabel ?? caption
        }
        return captions
    }
    /// The month under the finger: a horizontal pager over the previous, current and next months,
    /// which follows a swipe, can be caught mid-slide and settles a page at a time. Only the current
    /// month is in the accessibility tree and carries the peek, the rotors and the keyboard steps.
    /// Reduce Motion and Prefer Cross-Fade keep one page that fades between months.
    @ViewBuilder private func months(_ park:Park,_ data:Month,others:[Int:Month],scale:Double)->some View {
        let weeks=MonthPager.weeks(park,tonight:model.tonight(park),around:monthOffset),page=pageWidth
        if !paging {
            grid(park,data,scale:scale,current:true,weeks:weeks)
                .id(monthOffset)
                .transition(.opacity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:30).onEnded { drag in
                    guard abs(drag.translation.width)>abs(drag.translation.height)*1.5 else { return }
                    move(drag.translation.width<0 ? 1 : -1)
                })
        } else {
            ScrollView(.horizontal) {
                HStack(alignment:.top,spacing:0) {
                    ForEach(-1...1,id:\.self) { slot in pagerPage(park,data,others:others,offset:monthOffset+slot,scale:scale,weeks:weeks,width:page) }
                }.scrollTargetLayout()
            }
            .onChange(of:pageHeights[monthOffset+(position ?? 0)],initial:true) { _,height in follow(height) }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id:$position)
            .defaultScrollAnchor(.center,for:.initialOffset)
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _,phase in if phase == .idle { commit() } }
            .restsDecorationWhileScrolling()
            // Edge to edge: the page slides under the column's margins instead of being cut at them.
            .padding(.horizontal,-24)
            // A new width rebuilds the pager, which lands on the current month through its initial anchor.
            .id(pagerWidth)
            // Measured outside the negative padding, so the pager itself is 48 points wider.
            .onGeometryChange(for:Double.self) { $0.size.width } action:{ pageWidth=$0+48; pagerWidth=Int($0) }
        }
    }
    /// One of the pager's three pages: the month at `offset`, a neighbour ready to draw, or its skeleton.
    private func pagerPage(_ park:Park,_ data:Month,others:[Int:Month],offset:Int,scale:Double,weeks:Int,width:Double)->some View {
        Group {
            if offset==monthOffset { grid(park,data,scale:scale,current:true,weeks:weeks).ownType() }
            else if let page=others[offset] { grid(park,page,scale:scale,current:false,weeks:weeks).ownType() }
            else { skeleton(park,scale:scale,weeks:weeks).ownType() }
        }
        // Its own height, measured with its month (a slot keeps its height when its month changes).
        .fixedSize(horizontal:false,vertical:true)
        .onGeometryChange(for:PageHeight.self) { PageHeight(offset:offset,height:$0.size.height) } action:{ pageHeights[$0.offset]=$0.height }
        // As tall as the page in view: a taller neighbour shows its first weeks as it slides in.
        .frame(height:pagerHeight.map { CGFloat($0) },alignment:.top)
        .padding(.horizontal,NyxMetrics.pagePadding)
        .containerRelativeFrame(.horizontal) { length,_ in width>0 ? width : length }
        .accessibilityHidden(offset != monthOffset)
    }
    /// The pager takes the height of the page in view, on the shared spring once it has one, so the
    /// folded month is not held open to the next month's height and the next grows as it arrives.
    private func follow(_ height:Double?) {
        guard let height, height != pagerHeight else { return }
        if pagerHeight == nil || reduceMotion { pagerHeight=height } else { withAnimation(NyxMotion.spring) { pagerHeight=height } }
    }
    /// A page's measured height, with the month it was measured for.
    private nonisolated struct PageHeight: Equatable, Sendable { let offset:Int; let height:Double }
    /// The pager, unless motion should be still or cross-fade.
    private var paging:Bool { !(reduceMotion || access.crossFade) }
    /// The page in view when it differs from the current month and is ready to draw.
    private func visible(_ park:Park)->Int? {
        guard paging, let slot=position, slot != 0, ready(park,monthOffset+slot) else { return nil }
        return monthOffset+slot
    }
    private func ready(_ park:Park,_ offset:Int)->Bool { offset==monthOffset || prepared.contains(Self.pageKey(park,offset)) }
    static func pageKey(_ park:Park,_ offset:Int)->String { "\(park.id)|\(offset)" }
    /// The weekday initials over every page.
    private func weekdays(_ park:Park)->some View {
        ForEach(0..<7,id:\.self) { i in Text(park.calendar.veryShortWeekdaySymbols[(i+park.calendar.firstWeekday-1)%7]).font(.caption2).foregroundStyle(palette.muted).accessibilityHidden(true) }
    }
    /// One month's nights, `weeks` tall (the tallest of the three months in the pager), so a page
    /// never jumps mid-slide and a five-week window keeps no empty sixth row. In tonight's month the
    /// weeks already past fold under one "Past nights" row (`MonthPager.pastFold`), so the month opens
    /// on the nights still to plan; that page is as tall as it is, and the pager follows it (`months`).
    /// `scale` enlarges each night's little sky on a wide iPad. `current` is the month in the
    /// accessibility tree: only it has the long-press peek and the rotors, and only it shows the
    /// chosen night, so a neighbouring page never peeks in with a second selection.
    private func grid(_ park:Park,_ data:Month,scale:Double,current:Bool,weeks:Int)->some View {
        let focusedNight=wide && current ? focused(data)?.id : nil
        let ringed=Self.lightingOrder(data.stretch.nights.map(\.id).filter { data.inWindow.contains($0) },forward:forward)
        let drawn = !paging || landed.contains(Self.pageKey(park,Self.monthOffset(park,tonight:model.tonight(park),to:data.date)))
        let fold=MonthPager.pastFold(lead:data.lead,nights:data.nights.map(\.id),tonight:data.tonight)
        let past=Array(data.nights.prefix(fold)), ahead=Array(data.nights.dropFirst(fold))
        // A night chosen with the keyboard among the folded weeks opens them.
        let open=pastShown || past.contains { $0.id==focusedNight }
        let trailing=fold>0 ? 0 : max(0,weeks*7-data.lead-data.nights.count)
        let columns=Array(repeating:GridItem(.flexible(),spacing:2),count:7)
        func cell(_ night:Night)->some View {
            let events=model.events(night)
            let cell=NightCell(night:night,highlighted:data.inWindow.contains(night.id),stretchName:data.stretch.kind.spoken,isTonight:night.id==data.tonight,isPast:night.id<data.tonight,marker:events.marker(park:park),scale:scale,selected:night.id==focusedNight,
                               ringDrawn:drawn,ringDelay:Double(ringed.firstIndex(of:night.id) ?? 0)*Self.ringStagger)
            return Group {
                if current {
                    Button { choose(night) } label:{ cell }.buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityAddTraits(night.id==focusedNight ? .isSelected : [])
                        .accessibilityHint(String(localized:"Opens the score breakdown."))
                        .accessibilityInputLabels(Self.spokenNames(night))
                        .modifier(ShowerAction(route:showerRoute(night)) { showerPage=$0 })
                        .contextMenu {
                            Button("Open this night",systemImage:"arrow.up.right") { chosen=night;peeking=true }
                            Button("Why this score",systemImage:"chart.bar") { chosen=night }
                            if night.id>=data.tonight { goingItem(night); Button("Add to Calendar",systemImage:"calendar.badge.plus") { calendarNight=night }; FollowNightMenuItem(night:night) }
                            showerItem(night)
                            recordItem(night,tonight:data.tonight)
                        } preview: { NightPeek(night:night,isTonight:night.id==data.tonight,event:events.item(park:park,sky:night.sky,isTonight:night.id==data.tonight),closure:model.closure(park),danger:model.danger(park),shower:showerBest(night)).environment(\.nyx,palette).modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red)) }
                        // iPad: drag a night that has begun onto the Journal; everywhere, "Record this night".
                        .modifier(RecordableNight(night:night,enabled:recordable(night,tonight:data.tonight)) { record(night,tonight:data.tonight) })
                } else {
                    cell
                }
            }
        }
        // The weekday initials sit right over the nights they name: over the folded weeks when open, and
        // over the nights ahead under the fold row, never above the fold, detached from the grid.
        return VStack(spacing:6) {
            if fold>0 {
                DisclosureGroup(isExpanded:Binding(get:{ open },set:{ shown in
                    withAnimation(reduceMotion ? nil : NyxMotion.spring) { pastShown=shown; if !shown, past.contains(where:{ $0.id==focusedNight }) { focusedID=nil } }
                })) {
                    LazyVGrid(columns:columns,spacing:6) {
                        weekdays(park)
                        ForEach(50..<(50+data.lead),id:\.self) { _ in Color.clear.frame(height:78*scale) }
                        ForEach(past) { night in cell(night) }
                    }.padding(.top,6)
                } label:{
                    // The weeks it holds, as dates: "Oct 1 – 17", in the reader's own form.
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text("Past nights")
                        Spacer(minLength:8)
                        if let first=past.first?.id, let last=past.last?.id { Text(Self.span(first,last,park:park)).monospacedDigit() }
                    }
                    .font(.subheadline).foregroundStyle(palette.ink).frame(minHeight:44)
                    .accessibilityElement(children:.combine)
                }
                .tint(palette.ink)
            }
            // Once the past weeks are open, theirs are the initials over one continuous month.
            if !(fold>0 && open) { LazyVGrid(columns:columns,spacing:6) { weekdays(park) } }
            LazyVGrid(columns:columns,spacing:6) {
                // Ids apart from the folded weeks' and the sixth week's: a lazy grid drops repeated ids.
                if fold==0 { ForEach(50..<(50+data.lead),id:\.self) { _ in Color.clear.frame(height:78*scale) } }
                ForEach(ahead) { night in cell(night) }
                // The last weeks held open with invisible cells, as tall as real ones at any text size.
                if let sample=data.nights.first { ForEach(100..<(100+trailing),id:\.self) { _ in NightCell(night:sample,scale:scale).hidden().accessibilityHidden(true) } }
            }
        }
        .modifier(MonthRotors(enabled:current,best:Self.bestNights(data.nights,after:data.tonight),stretchTitle:data.stretch.kind.title,stretch:Self.rotor(data.stretch.nights.filter { data.inWindow.contains($0.id) })))
    }
    /// "Oct 1 – 17": the first and last nights folded away, in the park's calendar and the reader's language.
    /// `weekday`: "Tue, Jan 5 – Sat, Jan 9", for a stretch planned around days off.
    nonisolated static func span(_ first:Date,_ last:Date,park:Park,weekday:Bool=false,locale:Locale = .autoupdatingCurrent)->String {
        let base=Date.IntervalFormatStyle(locale:locale,calendar:park.calendar,timeZone:park.timeZone).month(.abbreviated).day()
        return (first..<max(first,last)).formatted(weekday ? base.weekday(.abbreviated) : base)
    }
    /// The showers marked in this month: where in reach each shows best, for its night's peek and page.
    private func prepareShowers() async {
        guard let park, model.rankingKey != nil else { return }
        await model.prepareShower()
        for night in month(park).nights {
            guard !Task.isCancelled else { return }
            if let route=showerRoute(night), let only=route.only { await model.prepareShower(only:only) }
        }
    }
    /// The page about the shower marked on a night: the next one's, or one farther ahead by its code (`PlanModel.isNextShowerPlanned`). Nil without a
    /// mark, and for a return already over.
    private func showerRoute(_ night:Night)->ShowerRoute? {
        let events=model.events(night)
        guard events.glyph == .meteors, let shower=events.shower, WhatsUpPanel.isComing(shower,now:model.present) else { return nil }
        return ShowerRoute(only:model.isNextShowerPlanned(shower.shower.code) ? nil : shower.shower.code,from:night.park,name:shower.shower.localizedName)
    }
    /// Where that shower shows best in reach, unless it is this very place and night.
    private func showerBest(_ night:Night)->ShowerPlan.Row? {
        guard let route=showerRoute(night), let plan=model.showerInReach(only:route.only)?.plan, !plan.isLed(by:night) else { return nil }
        return plan.recommended
    }
    @ViewBuilder private func showerItem(_ night:Night)->some View {
        if let route=showerRoute(night) { 
            // The calendar's own mark for a shower.
            Button { showerPage=route } label:{ Label { Text(route.title) } icon:{ SkyGlyph.menuMark(.meteors) } }
        }
    }
    /// A night the journal can keep: tonight or one before it, while the journal is open.
    private func recordable(_ night:Night,tonight:Date)->Bool { night.id<=tonight && !model.journalUnavailable }
    private func record(_ night:Night,tonight:Date) { recording=JournalPrefill.recording(night,tonight:tonight) }
    @ViewBuilder private func recordItem(_ night:Night,tonight:Date)->some View {
        if recordable(night,tonight:tonight) { Button("Record this night",systemImage:"book.closed") { record(night,tonight:tonight) } }
    }
    /// The breakdown a tap opens is a step toward the night, not an end: committing to it, and its
    /// own page, pushed in the sheet so the breakdown is one swipe back. Share follows in the breakdown.
    private func sheetActions(_ night:Night)->some View {
        ChosenNightActions(night:night) {
            // In the sheet, so its bar stays put on iOS 27 as a sheet's must (`SkyFullBleed`).
            NavigationLink { ParkDetailView(park:night.park,initialDate:night.id).environment(\.parkInSheet,true) } label:{ Label("Open this night",systemImage:"arrow.up.right") }
                .secondaryAction()
                .accessibilityHint("Opens that night at the park.")
        }
    }
    /// "I'm going" in a night's menu, as `GoingButton` offers it on the night's page: a switch, whose check says the night is kept.
    @ViewBuilder private func goingItem(_ night:Night)->some View {
        if !FieldNight.isOver(night.sky,at:model.present) {
            let going=GoingNights.shared.going(park:night.park,night:night.id)
            Toggle("I'm going",isOn:Binding(get:{ going != nil },set:{ _ in toggleGoing(night,going) }))
        }
    }
    /// `GoingButton`'s own steps: keep the night (or let it go), ask about reminders in context the
    /// first time, and keep watch.
    private func toggleGoing(_ night:Night,_ going:GoingNight?) {
        let store=GoingNights.shared
        goingChanged+=1
        if let going { store.stop(going); Task { await GoingWatch.check(model) }; return }
        guard store.go(night) else { goingFull=true; return }
        Task {
            if !notificationsEnabled, await UNUserNotificationCenterStatus.undecided() { goingExplainer=true }
            await GoingWatch.check(model)
        }
    }
    /// A month not yet worked out: quiet weeks of faint dots, the same size as the real page.
    private func skeleton(_ park:Park,scale:Double,weeks:Int)->some View {
        let sample=model.night(park)
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:2),count:7),spacing:6) {
            weekdays(park)
            ForEach(200..<(200+weeks*7),id:\.self) { _ in
                NightCell(night:sample,scale:scale).hidden()
                    .overlay { Circle().fill(palette.line.opacity(0.5)).frame(width:5*scale,height:5*scale) }
            }
        }
        .accessibilityHidden(true)
    }
    /// A slide has settled (or an arrow's spring has finished): the page in view becomes the month.
    /// Returns the month offset now current.
    @discardableResult private func commit()->Int {
        guard let slot=position, slot != 0 else { return monthOffset }
        let settled=MonthPager.commit(offset:monthOffset,position:slot)
        var still=Transaction(); still.disablesAnimations=true
        withTransaction(still) { monthOffset=settled.offset; position=settled.position }
        return settled.offset
    }
    /// What the ring marks, said once: the best stretch while forecasts reach it, else the darkest Moon,
    /// then the park's best night (`NightPlanner.best`, the night its page, Tonight and Best nights
    /// name) on tonight's month and on the month or stretch that holds it. How the ring is chosen is in
    /// the key under the month.
    private func windowPanel(_ park:Park,_ data:Month)->some View {
        let stretch=data.stretch, best=panelBest(park,data)
        let next=String(localized:"Next darkest stretch",comment:"Plan's month: the five darkest nights around the next new moon, which falls after the month shown.")
        return Panel { VStack(alignment:.leading,spacing:8) {
            // A stretch whose new Moon falls past the month is the next one, named here above the month
            // and never ringed in it (`stretch`).
            Label(stretch.kind == .moon && !stretch.inMonth && !stretch.nights.isEmpty ? next : stretch.kind.title,systemImage:"circle.circle").font(.subheadline).foregroundStyle(palette.muted)
            if let first=stretch.nights.first,let last=stretch.nights.last {
                let span=Self.span(first.id,last.id,park:park,weekday:true)
                // The next stretch's dates turn the month to it, so the heading's "Next" leads somewhere.
                if !stretch.inMonth, let night=Self.stretchMonthNight(stretch,after:data.nights.last?.id) {
                    Button { showStretch(night,park) } label:{
                        HStack(alignment:.firstTextBaseline,spacing:8) {
                            Text(verbatim:span).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                            Image(systemName:"chevron.forward").font(.subheadline.weight(.semibold)).foregroundStyle(palette.muted).accessibilityHidden(true)
                        }.frame(minHeight:44).contentShape(Rectangle())
                    }
                    // Words alone: an outline under Show Borders.
                    .buttonStyle(.nyxAction).hoverEffect(.highlight)
                    .accessibilityLabel(Text(verbatim:span))
                    .accessibilityHint(Text("Turns the calendar to that month.",comment:"Plan's month: the hint on the next darkest stretch's dates, which show the month that holds it."))
                    .accessibilityInputLabels([Text(verbatim:next),Text(verbatim:span)])
                } else {
                    Text(verbatim:span).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                }
                if let best {
                    bestNight(best,park)
                    // Why the best night can lie outside the ringed stretch, in one line where the two meet.
                    if let why=Self.apart(best:best,from:stretch,monthEnd:data.nights.last?.id) { Text(why).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                }
            } else if stretch.kind == .best {
                Text("No stretch stands out in these forecasts.",comment:"Plan's month: forecasts reach these nights, but no two in a row are better than Poor.").font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                if let best { bestNight(best,park) }
            } else {
                Text("These nights have passed. Look ahead to the next new moon.").font(.caption).foregroundStyle(palette.muted)
            }
        }.frame(maxWidth:.infinity,alignment:.leading) }
    }
    private func bestNight(_ best:Night,_ park:Park)->some View {
        Text(verbatim:[String(localized:"Best night"),park.dayLabel(best.id),NightVerdict.scored(best)].joined(separator:" · ")).font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
    }
    /// The night whose month holds a stretch shown beyond the month (`Stretch.inMonth` false): its first
    /// night under 12% lit after the month's last night, the new Moon a month's stretch is counted by
    /// (`stretch`); else its middle night. Nil for a stretch in the month, or with no nights.
    static func stretchMonthNight(_ stretch:Stretch,after last:Date?)->Date? {
        guard !stretch.inMonth, !stretch.nights.isEmpty else { return nil }
        let middle=stretch.nights[stretch.nights.startIndex+stretch.nights.count/2].id
        guard let last else { return middle }
        return stretch.nights.first { $0.id>last && $0.sky.moon.illumination<0.12 }?.id ?? middle
    }
    /// The month turned to a stretch's (`stretchMonthNight`), on the month's own motion: the pager's slide
    /// for the next month, the fade under Reduce Motion or for a longer jump (`move`).
    private func showStretch(_ night:Date,_ park:Park) {
        let target=Self.monthOffset(park,tonight:model.tonight(park),to:night)
        let offset=commit()
        guard target != offset else { return }
        move(target-offset)
        // The button goes with the month it stood over: say where the calendar turned.
        NightListener.announce(park.monthLabel(night),priority:.high)
    }
    /// The park's best night as the panel names it: on tonight's month, and on the month or stretch that holds it.
    private func panelBest(_ park:Park,_ data:Month)->Night? {
        let thisMonth=data.nights.contains { $0.id==data.tonight }
        return NightPlanner.best(model.nights(park,from:model.tonight(park),count:NightPlanner.horizon))
            .flatMap { best in thisMonth || (data.nights+data.stretch.nights).contains { $0.id==best.id } ? best : nil }
    }
    /// Why the park's best night is not in the ringed stretch, when it is not: the stretch keeps to
    /// nights a forecast reaches, or it is nights in a row, which one fine night alone can outscore (a lone
    /// 89 beside Fair nights, while two nights at 61 and 60 carry the ring). After `monthEnd` (the last night
    /// of the month shown) the best night may sit in a finer run, so the reason is only that the stretch is
    /// this month's.
    /// A moon stretch counts the moonlight the score counts (`SkyConditions.scoredMoonlight`, which
    /// weighs when the Moon is up), while a score also counts what the night's clouds are known to be
    /// and the hours of true darkness.
    nonisolated static func apart(best:Night,from stretch:Stretch,monthEnd:Date?=nil)->String? {
        guard !stretch.nights.isEmpty, !stretch.nights.contains(where:{ $0.id==best.id }) else { return nil }
        switch stretch.kind {
        case .best:
            if best.basis == .usual { return String(localized:"The stretch keeps to forecast nights; the best night lies beyond.") }
            // A night that only equals the stretch's best needs no reason: it scores no higher.
            guard stretch.nights.allSatisfy({ $0.score.value<best.score.value }) else { return nil }
            if let monthEnd, best.id>monthEnd { return String(localized:"The stretch is this month's best run of nights; the best night is in the next month.") }
            return String(localized:"The stretch is the best run of nights; one night alone scores higher.")
        case .moon:
            // "Past the forecasts" and "near the new moon", always: a night outside either may have less.
            // "This stretch", not "the ring": at accessibility sizes the month is a list with no ring.
            if best.basis != .usual { return String(localized:"Past the forecasts, this stretch has the least moonlight near the new moon; the best night is one a forecast reaches.") }
            return best.score.cloudPoints == nil ? String(localized:"Past the forecasts, this stretch has the least moonlight near the new moon; the score also counts the hours of true darkness.")
                : String(localized:"Past the forecasts, this stretch has the least moonlight near the new moon; the score also counts usual clouds and the hours of true darkness.")
        }
    }
    /// How the accessibility-size list's stretch was chosen (`Stretch.Kind.note`).
    /// Nil when the panel already says the stretch lies beyond the month.
    nonisolated static func stretchNote(_ stretch:Stretch)->String? {
        guard !stretch.nights.isEmpty, stretch.kind == .best || stretch.inMonth else { return nil }
        return stretch.kind.note
    }
    /// The accessibility-size list's key: it draws no dots, fills or streaks, and its rows say each night's score, basis
    /// and stretch in words. `stretch`: a night of the month carries the stretch's words; with none, the key says nothing of one.
    nonisolated static func listLegend(stretch:Bool)->String {
        stretch ? String(localized:"Each night shows its darkness score, from 0 to 100, and what the score rests on. Nights in the stretch above say so. A meteor shower's peak or a lunar eclipse you can see is named under its night; neither changes the score.")
            : String(localized:"Each night shows its darkness score, from 0 to 100, and what the score rests on. A meteor shower's peak or a lunar eclipse you can see is named under its night; neither changes the score.")
    }
    /// The key stays one tap away under the month rather than standing across it; the night cells and their
    /// VoiceOver labels already carry each night's own basis. Each mark the month draws is drawn again beside a phrase (`MarkKey`).
    /// `apartSaid`: the panel above already says why the best night lies outside the ring (`apart`),
    /// which is how the ring was chosen in that month's own terms, so the key leaves its stretch note out.
    @ViewBuilder private func legend(_ data:Month,apartSaid:Bool=false)->some View {
        let ahead=data.nights.filter { $0.id>=data.tonight }, ringed=ahead.contains { data.inWindow.contains($0.id) }
        DisclosureGroup(isExpanded:$legendShown) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment:.leading,spacing:8) {
                        Text(Self.listLegend(stretch:ringed))
                        if !apartSaid, let note=Self.stretchNote(data.stretch) { Text(note) }
                    }.font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                } else {
                    let events=Set(data.nights.compactMap { model.events($0).marker(park:$0.park)?.glyph })
                    MarkKeyView(key:MarkKey.make(ahead,past:ahead.count<data.nights.count,events:events,ring:ringed ? data.stretch.kind : nil,chosen:!apartSaid,differentiate:access.differentiate))
                }
            }.padding(.top,6).frame(maxWidth:.infinity,alignment:.leading)
        } label:{
            Text("What the marks mean").font(.subheadline).foregroundStyle(palette.ink).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        }
        .tint(palette.ink)
    }
    /// The chosen night beside the month: its breakdown, and the ways into that night (the park's
    /// page here or in a window of its own, and Calendar for nights still ahead).
    private func aside(_ night:Night)->some View {
        NightInspector(night:night,isTonight:night.id==model.tonight(night.park),closure:model.closure(night.park),danger:model.danger(night.park)) {
            ChosenNightActions(night:night) {
                Button { chosen=night;peeking=true } label:{ Label("Open this night",systemImage:"arrow.up.right") }.secondaryAction()
                OpenParkWindowButton(park:night.park,night:night.id).secondaryAction()
                if night.id>=model.tonight(night.park) { AddNightToCalendar(night:night) }
            }
        }
    }
    /// Opens or closes the inspector as the window's room and the person's choice allow.
    private func syncInspector() {
        let show=inspectorWanted && inspectorRoom
        if show != inspector { inspector=show }
    }
    /// A tap: in the inspector on a wide iPad (opening it again if it was closed), in a sheet otherwise.
    private func choose(_ night:Night) {
        if inspectorRoom {
            withAnimation(reduceMotion ? nil : NyxMotion.spring) { focusedID=night.id; inspectorWanted=true }
            ReviewPrompt.noteNightViewed(score:night.score.value)
        } else { chosen=night }
    }
    private func step(_ delta:Int) {
        guard let park else { return }
        // A slide still under way lands first, so a quick second ⌘→ steps from the month in view,
        // not from the month the slide is leaving.
        let offset=commit()
        guard let step=MonthPager.step(park,tonight:model.tonight(park),offset:offset,chosen:focusedID,delta:delta) else { return }
        if step.move != 0 { move(step.move) }
        withAnimation(reduceMotion ? nil : NyxMotion.spring) { focusedID=step.night }
    }
    /// One rotor stop per night: the day, its score and band, then what the score rests on, as the
    /// night's cell says it ("Moon and darkness only" for a night that counts no clouds).
    struct RotorNight: Identifiable { let id: Date; let label: String }
    static func rotor(_ nights:some Sequence<Night>)->[RotorNight] {
        nights.map { RotorNight(id:$0.id,label:Phrase.clauses([String(localized:"\($0.park.dayLabel($0.id)), \($0.score.value), \($0.score.band.label)")]+$0.standaloneBasisLabels)) }
    }
    /// The "Best nights" rotor: tonight onward, Excellent or better; if none, the three best. Date order.
    /// A night that counts no clouds stays in the list, as the grid shows it, and its label says so (`rotor`).
    static func bestNights(_ nights:[Night],after tonight:Date)->[RotorNight] {
        let ahead=nights.filter { $0.id>=tonight }
        let excellent=ahead.filter { $0.score.value>=ScoreBand.excellent.minimum }
        let chosen=excellent.isEmpty ? Array(NightPlanner.ranked(ahead).prefix(3)) : excellent
        return rotor(chosen.sorted { $0.id<$1.id })
    }
    /// What Voice Control accepts for a night: its day number, or weekday and day ("Tap 17", "Tap Friday 17").
    static func spokenNames(_ night:Night)->[Text] {
        // In the park's (Gregorian) calendar, like the grid's day numbers.
        let format=Date.FormatStyle(calendar:night.park.calendar,timeZone:night.park.timeZone).weekday(.wide).day()
        return [Text(night.park.calendar.component(.day,from:night.id),format:.number),Text(verbatim:night.id.formatted(format))]
    }
    private func monthEvents(_ nights:[Night],park:Park)->[Date:String] {
        Dictionary(nights.compactMap { night in model.events(night).marker(park:park).map { (night.id,$0.name) } },uniquingKeysWith:{ first,_ in first })
    }
    /// A `nyx://calendar` link: that park, and that month (this month when the link names none).
    private func show(_ request:CalendarRequest) {
        commands?.calendarRequest=nil
        guard let target=model.park(request.parkID) else { return }
        if request.closesNight { chosen=nil }
        parkID=target.id
        let months=Self.monthOffset(target,tonight:model.tonight(target),year:request.year,month:request.month)
        // The pager returns to its current slot with the month, so an arrow's spring still landing
        // cannot add its slot to the month the link asked for.
        var still=Transaction(); still.disablesAnimations=true
        withTransaction(still) { monthOffset=months; position=0 }
    }
    /// The first of tonight's month at the park, which every month offset counts from. Tonight's
    /// month, not the clock's: at 1 AM on the 1st, tonight is still last month's last night.
    nonisolated static func baseMonth(_ park:Park,tonight:Date)->Date {
        park.calendar.date(from:park.calendar.dateComponents([.year,.month],from:tonight)) ?? tonight
    }
    /// Months from tonight's month to the one holding `date`.
    nonisolated static func monthOffset(_ park:Park,tonight:Date,to date:Date)->Int {
        let calendar=park.calendar
        let target=calendar.date(from:calendar.dateComponents([.year,.month],from:date)) ?? date
        return calendar.dateComponents([.month],from:baseMonth(park,tonight:tonight),to:target).month ?? 0
    }
    /// Months from tonight's month to the one a link names (tonight's month when it names none).
    nonisolated static func monthOffset(_ park:Park,tonight:Date,year:Int?,month:Int?)->Int {
        guard let year, let month else { return 0 }
        let base=park.calendar.dateComponents([.year,.month],from:tonight)
        return (year-(base.year ?? year))*12+(month-(base.month ?? month))
    }
    /// The arrows, the month bar's buttons and the keyboard: the pager slides on the shared spring
    /// and the month changes once it lands; a jump of more than a month (or the fading page) changes at once.
    private func move(_ offset:Int) {
        guard paging, !typeSize.isAccessibilitySize, abs(offset)==1 else {
            withAnimation(NyxMotion.spring(reduced:reduceMotion)) { monthOffset+=offset }
            return
        }
        // A slide still under way finishes first, so the next month is always in the window.
        commit()
        withAnimation(NyxMotion.spring,completionCriteria:.logicallyComplete) { position=offset } completion:{ commit() }
    }
    /// The pause between one ringed night lighting and the next as a month lands.
    nonisolated static let ringStagger=0.06
    /// The ringed nights in the order they light: along the way the month moved (date order going
    /// forward, latest first going back).
    nonisolated static func lightingOrder(_ nights:[Date],forward:Bool)->[Date] { forward ? nights : nights.reversed() }
    /// The nights in a row the ring marks.
    struct Stretch {
        nonisolated enum Kind: Sendable {
            /// The best two to five nights in a row by score, all Good or better where two such nights come in a
            /// row and never Poor, while a forecast (or an early look) reaches them. With no nights: forecasts reach this month and no two nights in a row earn it.
            case best
            /// Beyond the forecasts: the five nights with the least moonlight near a new moon.
            case moon
            var title:String { self == .best ? String(localized:"Best stretch") : String(localized:"Darkest moon stretch") }
            /// What VoiceOver adds to a ringed night.
            var spoken:String { self == .best ? String(localized:"In the best stretch") : String(localized:"In the darkest moon stretch") }
            /// How it was chosen: the drawn key (`MarkKey`) and the accessibility-size list say it in the same words.
            var note:String {
                self == .best ? String(localized:"The best stretch is two to five forecast nights in a row with the highest total score: Good or better where two such nights come in a row, and never Poor. A closure can still change the best choice.")
                    : String(localized:"Past the forecasts, the darkest moon stretch is the five nights near the new moon with the least moonlight. Their clouds are not known yet.")
            }
        }
        let kind:Kind
        let nights:ArraySlice<Night>
        /// False when the stretch shown is the next one, beyond this month.
        let inMonth:Bool
    }
    /// The ring, ignoring nights already past. While forecasts exist, it marks the two to five consecutive
    /// nights with the highest total score (the longer run on a tie, then the earlier). Where two or more nights
    /// in a row are Good or better, only runs of such nights are weighed: the ring says which nights to take off
    /// work, and a higher total alone kept a weak night at an end (Joshua Tree's 45, 53, 61, 68, 67 now rings the
    /// last three). Where none are, no night of the run is Poor, so "best" never stands on a 10 (DECISIONS
    /// 2026-12-19; Kenai Fjords' best five in a row were 61, 53, 10, 13 and 14). One fine night with none beside
    /// it can lie outside: `apart` says why. Two forecast nights are
    /// enough, so a forecast a week old still names its own. With no such run it falls back to the five
    /// consecutive nights past every forecast with the least moonlight the score counts (`SkyConditions.scoredMoonlight`,
    /// summed on a 0.001 grid); on a tie, the stretch holding the best of those nights
    /// (`NightPlanner.best`), then the least lit, then the earliest. Such a stretch only counts if it
    /// really sits near a new moon (some night under 12% lit), since late in a month the few left may
    /// be bright. A moon stretch belongs to this month only if its new Moon does: some night under 12%
    /// lit inside the month itself (DECISIONS 2026-12-15). Otherwise the next one ahead is returned, with
    /// `inMonth` false: the darkest stretch around the first new Moon after the month (its run of nights
    /// under 12% lit), never one a lunation further on. Mid-December 2026 at Joshua Tree, with the month's
    /// own new Moon past, that is January 4 to 8, not December 31 to January 4.
    static func stretch(_ nights:[Night],month:[Night],after tonight:Date)->Stretch {
        guard let first=month.first?.id,let last=month.last?.id else { return Stretch(kind:.moon,nights:[],inMonth:false) }
        func inMonth(_ night:Night)->Bool { night.id>=first && night.id<=last }
        func forecast(_ night:Night)->Bool { night.id>=tonight && night.basis != .usual }
        func total(_ run:Range<Int>)->Int { nights[run].reduce(0) { $0+$1.score.value } }
        let runs=nights.indices.flatMap { i in (2...5).map { i..<(i+$0) } }.filter { run in
            run.upperBound<=nights.count && nights[run].allSatisfy { forecast($0) && $0.score.band != .poor } && nights[run].contains(where:inMonth)
        }
        // Nights worth going for come first: with two Good nights in a row, only runs of Good nights are weighed.
        let good=runs.filter { nights[$0].allSatisfy { $0.score.value>=ScoreBand.good.minimum } }
        let best=(good.isEmpty ? runs : good).max { a,b in
            if total(a) != total(b) { return total(a)<total(b) }
            return a.count != b.count ? a.count<b.count : a.lowerBound>b.lowerBound
        }
        if let best { return Stretch(kind:.best,nights:nights[best],inMonth:true) }
        // The Moon's ring says "past the forecasts": never on a night one reaches.
        let starts=nights.indices.filter { i in i+5<=nights.count && nights[i].id>=tonight && nights[i..<(i+5)].allSatisfy { $0.basis == .usual } }
        // What an empty answer means: forecasts reach the month and no run earned the ring, or the nights have passed.
        let none=nights.contains { inMonth($0) && forecast($0) } ? Stretch(kind:.best,nights:[],inMonth:true) : Stretch(kind:.moon,nights:[],inMonth:false)
        func light(_ i:Int)->Double { NightPlanner.tieGrid(nights[i..<(i+5)].reduce(0) { $0+$1.sky.scoredMoonlight },0.001) }
        func lit(_ i:Int)->Double { nights[i..<(i+5)].reduce(0) { $0+$1.sky.moon.illumination } }
        func dark(_ night:Night)->Bool { night.sky.moon.illumination<0.12 }
        // The month's own new Moon: a night under 12% lit inside the month, within the five.
        func newInMonth(_ i:Int)->Bool { nights[i..<(i+5)].contains { dark($0) && $0.id>=first && $0.id<=last } }
        // Moonless nights tie on moonlight, so the stretch that holds the night the panel names as best wins them.
        func darkest(_ candidates:[Int])->Int? {
            let best=NightPlanner.best(Set(candidates.flatMap { Array($0..<($0+5)) }).map { nights[$0] })?.id
            func holds(_ i:Int)->Bool { nights[i..<(i+5)].contains { $0.id==best } }
            return candidates.min { a,b in
                if light(a) != light(b) { return light(a)<light(b) }
                if holds(a) != holds(b) { return holds(a) }
                return lit(a) != lit(b) ? lit(a)<lit(b) : a<b
            }
        }
        if let best=darkest(starts.filter(newInMonth)) { return Stretch(kind:.moon,nights:nights[best..<(best+5)],inMonth:true) }
        // The next new Moon: the first run of nights under 12% lit after the month.
        guard let opens=nights.indices.first(where:{ nights[$0].id>last && dark(nights[$0]) }) else { return none }
        let run=opens..<(nights[opens...].firstIndex { !dark($0) } ?? nights.endIndex)
        guard let next=darkest(starts.filter { i in (i..<(i+5)).overlaps(run) }) else { return none }
        return Stretch(kind:.moon,nights:nights[next..<(next+5)],inMonth:false)
    }
}
/// The month's VoiceOver rotors ("Best nights" and the ring's stretch), on the current page only.
private struct MonthRotors: ViewModifier {
    let enabled:Bool
    let best:[CalendarView.RotorNight]
    let stretchTitle:String
    let stretch:[CalendarView.RotorNight]
    @ViewBuilder func body(content:Content)->some View {
        if enabled {
            content
                .accessibilityRotor(Text("Best nights"),entries:best,entryID:\.id,entryLabel:\.label)
                .accessibilityRotor(Text(stretchTitle),entries:stretch,entryID:\.id,entryLabel:\.label)
        } else { content }
    }
}
/// The months whose rings have drawn in since launch: the landing beat plays once per month shown.
@MainActor enum MonthLanding {
    static var seen:Set<String>=[]
}
/// What a night chosen on the month offers, in its sheet and in the wide iPad's inspector alike:
/// "I'm going", then the screen's ways into the night (`more`). The park's closure is said once, under
/// the score both stand below (`ScoreBreakdownView.closure`), so it is read before the commitment and
/// never again at its foot (DECISIONS 2026-12-15, "A closure is said once"); the peek, with no closure
/// under its score, names it itself (`NightPeek`).
struct ChosenNightActions<More: View>: View {
    let night:Night
    @ViewBuilder var more:More
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            GoingButton(night:night,alignment:.leading)
            more
        }
    }
}
#Preview("Calendar") { NavigationStack { CalendarView() }.environment(PlanModel()).preferredColorScheme(.dark) }
/// One park's month with an alert in its latest park update: on a phone's width, where no breakdown stands beside it.
@MainActor private func previewCalendar(_ title:String,category:String)->some View {
    let model=PlanModel()
    if let home=model.home { model.enrichments[home.id]=ParkEnrichment(updated:.now,alerts:[ParkAlert(id:"preview",title:title,description:"",category:category)],programs:[],description:nil) }
    return NavigationStack { CalendarView() }.environment(model).preferredColorScheme(.dark)
}
#Preview("Calendar • short and wide",traits:.landscapeLeft) { previewCalendar(previewClosure,category:"Park Closure") }
#Preview("Calendar • closure under the name") { previewCalendar(previewClosure,category:"Park Closure") }
#Preview("Calendar • closure under the name, AX5") { previewCalendar(previewClosure,category:"Park Closure").dynamicTypeSize(.accessibility5) }
#Preview("Calendar • danger under the name") { previewCalendar("Extreme Heat Warning",category:"Danger") }

#Preview("Night cell • forecast / unknown / moon window") { let m=PlanModel();if let p=m.home { let n=m.night(p);HStack { NightCell(night:n);NightCell(night:n,highlighted:true) }.frame(width:150).padding().background(.black) } }
#Preview("Night cell • ring drawing in") {
    @Previewable @State var drawn=false
    let m=PlanModel()
    if let p=m.home {
        let n=m.night(p)
        VStack(spacing:16) {
            HStack { ForEach(0..<5,id:\.self) { i in NightCell(night:n,highlighted:true,ringDrawn:drawn,ringDelay:Double(i)*0.06) } }
            Button { drawn.toggle() } label:{ Text(verbatim:drawn ? "Undraw" : "Draw in") }
        }.padding().background(.black).preferredColorScheme(.dark)
    }
}
/// Sample closure text for the previews (an NPS alert's title, never shipped).
private let previewClosure="Keys View Road closed at night for repairs through the end of the month"
/// The night sheet a tap opens, as `CalendarView.sheetActions` builds it, with or without the park's closure.
@MainActor private func previewNightSheet(closure:String?)->some View {
    let m=PlanModel()
    return Group {
        if let p=m.home {
            let n=m.night(p)
            NavigationStack {
                ScoreBreakdownView(night:n,isTonight:true,actions:AnyView(ChosenNightActions(night:n) {
                    NavigationLink { EmptyView() } label:{ Label("Open this night",systemImage:"arrow.up.right") }.secondaryAction()
                }),closure:closure)
            }
        }
    }.environment(m).preferredColorScheme(.dark)
}
/// The sheet's actions alone (they sit at the foot of the breakdown, below a preview's first screen).
@MainActor private func previewNightActions()->some View {
    let m=PlanModel()
    return Group {
        if let p=m.home {
            ChosenNightActions(night:m.night(p)) { Button { } label:{ Label("Open this night",systemImage:"arrow.up.right") }.secondaryAction() }
        }
    }.padding(24).frame(width:402,alignment:.leading).background(.black).environment(m).preferredColorScheme(.dark)
}
#Preview("Night sheet") { previewNightSheet(closure:nil) }
#Preview("Night sheet • closure (said once, under the score)") { previewNightSheet(closure:previewClosure) }
#Preview("Night sheet • closure, AX5") { previewNightSheet(closure:previewClosure).dynamicTypeSize(.accessibility5) }
#Preview("Night sheet actions") { previewNightActions() }
#Preview("Night sheet actions • AX5") { ScrollView { previewNightActions() }.background(.black).dynamicTypeSize(.accessibility5) }
#Preview("Night sheet actions • night vision") {
    previewNightActions().environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true))
}
#Preview("Night peek • closure") { let m=PlanModel();if let p=m.home { NightPeek(night:m.night(p),isTonight:true,closure:previewClosure).preferredColorScheme(.dark) } }
#Preview("Night peek • danger") { let m=PlanModel();if let p=m.home { NightPeek(night:m.night(p),isTonight:true,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.").preferredColorScheme(.dark) } }
#Preview("Night peek • AX5") { let m=PlanModel();if let p=m.home { ScrollView { NightPeek(night:m.night(p),isTonight:true,closure:previewClosure) }.background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) } }
/// The month pager's arithmetic, apart from the view so it can be tested.
nonisolated enum MonthPager {
    /// A settled slide: the slot in view joins the month offset and the pager returns to slot 0,
    /// which then draws that same month.
    static func commit(offset:Int,position:Int?)->(offset:Int,position:Int) { (offset+(position ?? 0),0) }
    /// The night ids (each local noon) of the month `offset` months from tonight's month.
    static func evenings(_ park:Park,tonight:Date,offset:Int)->[Date] {
        let base=CalendarView.baseMonth(park,tonight:tonight)
        let month=park.calendar.date(byAdding:.month,value:offset,to:base) ?? base
        let count=park.calendar.range(of:.day,in:.month,for:month)?.count ?? 30
        return (0..<count).map { park.evening(park.date(month,addingDays:$0)) }
    }
    /// How many of a month's first nights fold away under "Past nights": the whole weeks before
    /// tonight's week (`lead` blank days start the first). None when tonight is not in the month or
    /// falls in its first week, so a month never opens on a lone fold row.
    static func pastFold(lead:Int,nights:[Date],tonight:Date)->Int {
        guard let index=nights.firstIndex(of:tonight) else { return 0 }
        return max(0,(lead+index)/7*7-lead)
    }
    /// Weeks a month spans in the park's calendar (4 to 6).
    static func weeks(_ park:Park,tonight:Date,offset:Int)->Int {
        let base=CalendarView.baseMonth(park,tonight:tonight)
        let month=park.calendar.date(byAdding:.month,value:offset,to:base) ?? base
        let count=park.calendar.range(of:.day,in:.month,for:month)?.count ?? 30
        let lead=(park.calendar.component(.weekday,from:month)-park.calendar.firstWeekday+7)%7
        return (lead+count+6)/7
    }
    /// The pager's height in weeks: the tallest of the month at `offset` and its two neighbours, so
    /// it changes only when the window of three months moves, never during a slide.
    static func weeks(_ park:Park,tonight:Date,around offset:Int)->Int {
        (offset-1...offset+1).map { weeks(park,tonight:tonight,offset:$0) }.max() ?? 6
    }
    /// The night a month focuses: the chosen one when it is in the month, else tonight, else the first.
    static func focus(_ ids:[Date],chosen:Date?,tonight:Date)->Date? {
        ids.first { $0==chosen } ?? ids.first { $0==tonight } ?? ids.first
    }
    /// A keyboard step from the month at `offset`: the night it lands on and how many months the
    /// pager moves to show it (0 within the month, ±1 across its edge).
    static func step(_ park:Park,tonight:Date,offset:Int,chosen:Date?,delta:Int)->(night:Date,move:Int)? {
        guard let current=focus(evenings(park,tonight:tonight,offset:offset),chosen:chosen,tonight:park.evening(tonight)) else { return nil }
        let next=park.date(current,addingDays:delta)
        return (next,CalendarView.monthOffset(park,tonight:tonight,to:next)-offset)
    }
}
