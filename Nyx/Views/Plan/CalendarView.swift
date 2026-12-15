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
                .overlay(alignment:.topTrailing) { if let marker { SkyGlyph(SkyGlyph.Kind(marker.glyph),color:palette.ink.opacity(isPast ? 0.5 : 1)).frame(width:12,height:12).offset(x:15,y:-3) } }
            Canvas { context,size in
                // Size follows the score on a curve, so a 95 night reads clearly larger than a 70.
                let center=CGPoint(x:size.width/2,y:size.height/2),radius=(1.5+8*pow(Double(night.score.value)/100,1.5))*scale
                // A past night is its date alone: it can no longer be chosen, and a row of grey dots read
                // as half a month of nights still to plan.
                if isPast { return }
                let mark=NightMark.mark(night,differentiate:access.differentiate)
                mark.draw(in:&context,center:center,radius:radius,fill:night.basis.fill,color:palette.accent,fillOpacity:palette.markOpacity(score:night.score.value),stroke:palette.stroke)
            }.frame(height:28*scale)
            // The ring and its soft halo (the stretch glows a little, like a dark sky does), behind the dot.
            .background { if highlighted && !isPast { ring } }
            .accessibilityHidden(true)
            // Space, not hidden text: a hidden placeholder stretched the date's text frame over the whole cell.
            if isPast { Color.clear.frame(height:scoreLine) }
            // As tall as the score line, so an overcast night's date sits on its row; the score stays
            // beside the cloud, so a ringed stretch never hides the numbers it was chosen by. The number
            // alone is centred, under its date and dot, and the cloud hangs off its leading side.
            else if let cloud=night.cloudCover,cloud>75 {
                Text("\(night.score.value)").monospacedDigit().fontWeight(.medium)
                    .overlay(alignment:.leading) { Image(systemName:"cloud.fill").imageScale(.small).alignmentGuide(.leading) { $0[.trailing]+2 } }
                    .font(.caption2).foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.8).frame(height:scoreLine)
            }
            // Medium weight: at 11 pt the thin diagonals of a regular "7" fade into the sky.
            else { Text("\(night.score.value)").font(.caption2.monospacedDigit().weight(.medium)).foregroundStyle(palette.muted) }
        }.frame(maxWidth:.infinity,minHeight:78*scale)
            .background { if selected { RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).fill(palette.ink.opacity(palette.nightVision ? 0.16 : 0.1)).overlay(RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).stroke(palette.ink.opacity(0.45),lineWidth:0.8*palette.stroke)) } }
            .contentShape(.hoverEffect,RoundedRectangle(cornerRadius:NyxMetrics.chipRadius)).contentShape(Rectangle())
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(spoken)
    }
    private var ring: some View {
        ZStack {
            Circle().fill(palette.accent.opacity(0.22*access.glow)).frame(width:18*scale,height:18*scale).blur(radius:5*scale)
                .opacity(ringDrawn ? 1 : 0)
            Circle().trim(from:0,to:ringDrawn ? 1 : 0).stroke(palette.accent.opacity(0.65),lineWidth:0.7*palette.stroke)
                .rotationEffect(.degrees(-90)).frame(width:25*scale,height:25*scale)
        }
        .animation(reduceMotion ? nil : NyxMotion.spring.delay(ringDelay),value:ringDrawn)
    }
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
/// The long-press preview: one night at a glance.
struct NightPeek: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.largeTitle) private var scoreSize=44.0
    let night:Night
    var isTonight=false
    /// The night's eclipse or shower peak, when it has one.
    var event:WhatsUp.Item?=nil
    /// The park's closure (`PlanModel.closure`): the peek's menu offers "I'm going" too.
    var closure:String?=nil
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.center,spacing:16) {
                MoonView(geometry:AstronomyEngine().moon(for:night).geometry).frame(width:56,height:56)
                VStack(alignment:.leading,spacing:4) {
                    Text(night.park.dayLabel(night.id)).font(.headline).foregroundStyle(palette.ink)
                    Text(night.sky.moon.name).font(.subheadline).foregroundStyle(palette.muted)
                }
                Spacer(minLength:12)
                VStack(alignment:.trailing,spacing:2) {
                    Text("\(night.score.value)").scoreNumeral(size:min(scoreSize,72),accent:palette.accent)
                    // The band; what the score rests on is the line below, in full.
                    Text(night.score.band.label).font(.caption).foregroundStyle(palette.muted)
                }
            }
            if night.sky.darkHours==0 { Text(SkyConditions.noDarknessMessage(tonight:isTonight)).font(.subheadline).foregroundStyle(palette.ink) }
            else { Text("True darkness \(night.park.time(night.sky.darkStart)) – \(night.park.time(night.sky.darkEnd))").font(.subheadline).foregroundStyle(palette.ink) }
            Text(Sentences.join([night.basisCaption(typical:true) ?? night.cloudCover.map { String(localized:"Clouds \(Int($0.rounded()))% on average") } ?? "",night.smokeSentence(tonight:isTonight) ?? ""])).font(.caption).foregroundStyle(palette.muted)
            if let closure { ClosureLabel(closure) }
            if let event {
                Divider().overlay(palette.line)
                HStack(alignment:.top,spacing:12) {
                    SkyGlyph(item:event.kind,color:palette.accent).frame(width:18,height:18)
                    VStack(alignment:.leading,spacing:3) {
                        Text([event.title,event.value].compactMap { $0 }.joined(separator:" · ")).font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                        Text(event.detail).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
        }.padding(20).frame(width:typeSize.isAccessibilitySize ? 380 : 320).background(Color.black)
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
    @State private var peeking=false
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
    var body: some View {
        ScrollView {
            if let park {
                let pages=pages(park), data=pages.current
                // The month bar and the ring's panel follow the page in view as soon as it is ready.
                let shown=visible(park).flatMap { pages.others[$0] } ?? data
                VStack(alignment:.leading,spacing:short ? 12 : 24) {
                    // The answer first (the month's darkest stretch), then the month it is ringed in: the
                    // nights you can still plan are not left under half a month already past.
                    heading(park); windowPanel(park,shown); monthBar(park,shown)
                    if typeSize.isAccessibilitySize { list(park,data) } else { months(park,data,others:pages.others,scale:wide && width>=640 ? 1.3 : 1) }
                    LongViewLink(park:park); legend(shown,apartSaid:panelBest(park,shown).flatMap { Self.apart(best:$0,from:shown.stretch) } != nil)
                }.padding(.horizontal,NyxMetrics.pagePadding).padding(.top,short ? 16 : NyxMetrics.pagePadding).padding(.bottom,NyxMetrics.pagePadding).clipped().readableColumn(wide ? 760 : WideLayout.readableWidth)
            } else if waiting { ConstellationLoader().frame(maxWidth:.infinity).padding(.top,80) }
        }.restsDecorationWhileScrolling().background(NightBackground(seed:park?.id ?? "nyx",park:park,veil:0.45))
            // `-nyx-legend` (DEBUG): the key open, at the foot of the page, for review captures.
            .defaultScrollAnchor(DebugScenario.isEnabled("legend") ? .bottom : nil)
            .background { Color.clear.ignoresSafeArea().onGeometryChange(for:Double.self) { $0.size.height } action:{ screenHeight=$0 } }
            // The bar (Plan's picker) as wide as the month under it, so their edges line up.
            .safeAreaBar(edge:.top,spacing:0) { if let bar { bar.readableColumn(wide ? 760 : WideLayout.readableWidth) } }
            .measuringWidth($width)
            .inspector(isPresented:Binding(get:{ inspector },set:{ open in inspector=open; if !open { inspectorWanted=false } })) {
                // The page in view, so a keyboard step across a month's edge shows its night while the page
                // slides. Only that one night is worked out here, not its month.
                if let park, let id=MonthPager.focus(MonthPager.evenings(park,tonight:model.tonight(park),offset:visible(park) ?? monthOffset),chosen:focusedID,tonight:park.evening(model.tonight(park))) {
                    aside(model.night(park,on:id))
                }
            }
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
            .task(id:park?.id) { if let park { await model.refresh([park]) } }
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
            .onChange(of:commands?.calendarRequest,initial:true) { _,request in if let request { show(request) } }
            .sheet(item:$calendarNight) { night in CalendarEditor(draft:CalendarDraft(night:night,closure:model.closure(night.park))) { calendarNight=nil }.ignoresSafeArea().nyxPresentation() }
            .sheet(item:$recording) { prefill in NavigationStack { JournalEditorView(prefill:prefill) }.nyxPresentation() }
            .sheet(item:$chosen,onDismiss:{peeking=false}) { night in NavigationStack { if peeking { ParkDetailView(park:night.park,initialDate:night.id).toolbar { ToolbarItem(placement:.cancellationAction) { Button(role:.close) { chosen=nil } } }.environment(\.parkInSheet,true) } else { ScoreBreakdownView(night:model.night(night.park,on:night.id),isTonight:night.id==model.tonight(night.park),actions:AnyView(sheetActions(model.night(night.park,on:night.id)))) } }.nyxPresentation()
                .onAppear { ReviewPrompt.noteNightViewed(score:night.score.value) } }
            .sheet(isPresented:$goingExplainer) { GoingExplainer { granted in notificationsEnabled=granted; Task { await GoingWatch.check(model) } }.nyxPresentation() }
            .alert("Nyx keeps watch on four nights at a time",isPresented:$goingFull) { Button("OK",role:.cancel) {} } message:{
                Text("Let one of them go first, on Tonight or on its own page.")
            }
            .sensoryFeedback(.selection,trigger:goingChanged)
            // iPad keyboard: ⌘← and ⌘→ move the chosen night, turning the month at its edges.
            .nightKeys(enabled:wide && chosen == nil) { delta in step(delta) }
            #if DEBUG
            // Review captures: `-nyx-night-sheet` opens the park's best night's breakdown, as a tap does.
            .task(id:park?.id) { if DebugScenario.isEnabled("night-sheet"), let park, let best=NightPlanner.best(model.nights(park,from:model.tonight(park),count:NightPlanner.horizon)) { chosen=best } }
            #endif
    }
    /// The park whose month this is, as the page's title: its state and Dark Sky status above it
    /// (data, not a slogan), and the name itself the menu that changes it.
    @ViewBuilder private func heading(_ park:Park)->some View {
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
            // The park's closure, said once a month before any night: a night's menu offers "I'm going", and
            // VoiceOver hears no peek (the sheet and inspector show it in words, `ChosenNightActions`).
            .accessibilityValue(model.closure(park).map { Sentences.join([Sentences.end(park.shortName),Sentences.end(ClosureLine.spoken($0))]) } ?? park.shortName).accessibilityInputLabels([Text("Park"),Text("Choose park"),Text(park.shortName)])
        }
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
                        Text("Past nights").font(.headline)
                        Text("\(past.count) nights").font(.subheadline)
                    }.foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                    .accessibilityElement(children:.combine)
                }
                .tint(palette.muted)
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
            }.buttonStyle(.plain).accessibilityElement(children:.ignore)
                .accessibilityLabel(Sentences.join([night.spokenSummary(.calendar(event:model.events(night).marker(park:park)?.name)),stretch ? Sentences.end(data.stretch.kind.spoken) : ""]))
                .accessibilityHint(String(localized:"Opens the score breakdown."))
                .accessibilityAction(named:"Open this night") { chosen=night;peeking=true }
                .contextMenu {
                    Button("Open this night",systemImage:"arrow.up.right") { chosen=night;peeking=true }
                    Button("Why this score",systemImage:"chart.bar") { chosen=night }
                    if night.id>=data.tonight { goingItem(night); Button("Add to Calendar",systemImage:"calendar.badge.plus") { calendarNight=night }; FollowNightMenuItem(night:night) }
                    recordItem(night,tonight:data.tonight)
                } preview: {
                    // As on the month: the menu offers "I'm going", so its peek names the park's closure.
                    NightPeek(night:night,isTonight:night.id==data.tonight,event:model.events(night).item(park:park,sky:night.sky,isTonight:night.id==data.tonight),closure:model.closure(park)).environment(\.nyx,palette).modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red))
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
            if offset==monthOffset { grid(park,data,scale:scale,current:true,weeks:weeks) }
            else if let page=others[offset] { grid(park,page,scale:scale,current:false,weeks:weeks) }
            else { skeleton(park,scale:scale,weeks:weeks) }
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
                        .accessibilityInputLabels(Self.spokenNames(night))
                        .contextMenu {
                            Button("Open this night",systemImage:"arrow.up.right") { chosen=night;peeking=true }
                            Button("Why this score",systemImage:"chart.bar") { chosen=night }
                            if night.id>=data.tonight { goingItem(night); Button("Add to Calendar",systemImage:"calendar.badge.plus") { calendarNight=night }; FollowNightMenuItem(night:night) }
                            recordItem(night,tonight:data.tonight)
                        } preview: { NightPeek(night:night,isTonight:night.id==data.tonight,event:events.item(park:park,sky:night.sky,isTonight:night.id==data.tonight),closure:model.closure(park)).environment(\.nyx,palette).modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red)) }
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
                    .font(.subheadline).foregroundStyle(palette.muted).frame(minHeight:44).contentShape(Rectangle())
                    .accessibilityElement(children:.combine)
                }
                .tint(palette.muted)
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
    nonisolated static func span(_ first:Date,_ last:Date,park:Park)->String {
        let format=Date.IntervalFormatStyle(calendar:park.calendar,timeZone:park.timeZone).month(.abbreviated).day()
        return (first..<max(first,last)).formatted(format)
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
        ChosenNightActions(night:night,closure:model.closure(night.park)) {
            // In the sheet, so its bar stays put on iOS 27 as a sheet's must (`SkyFullBleed`).
            NavigationLink { ParkDetailView(park:night.park,initialDate:night.id).environment(\.parkInSheet,true) } label:{ Label("Open this night",systemImage:"arrow.up.right").frame(minHeight:30) }
                .secondaryAction()
                .accessibilityHint("Opens that night at the park.")
        }
    }
    /// "I'm going" in a night's menu, as `GoingButton` offers it on the night's page: kept, it reads "Not going".
    @ViewBuilder private func goingItem(_ night:Night)->some View {
        if !FieldNight.isOver(night.sky,at:model.present) {
            let going=GoingNights.shared.going(park:night.park,night:night.id)
            Button(going == nil ? "I'm going" : "Not going",systemImage:going == nil ? "checkmark.circle" : "checkmark.circle.fill") { toggleGoing(night,going) }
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
        return Panel { VStack(alignment:.leading,spacing:8) {
            Label(stretch.kind == .moon && !stretch.inMonth && !stretch.nights.isEmpty ? String(localized:"The next darkest moon stretch") : stretch.kind.title,systemImage:"circle.circle").font(.subheadline).foregroundStyle(palette.muted)
            if let first=stretch.nights.first,let last=stretch.nights.last {
                Text("\(park.dayLabel(first.id)) – \(park.dayLabel(last.id))").font(.system(.title3,design:.serif)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                if let best {
                    Text(verbatim:[String(localized:"Best night"),park.dayLabel(best.id),NightVerdict.scored(best)].joined(separator:" · ")).font(.subheadline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                    // Why the best night can lie outside the ringed stretch, in one line where the two meet.
                    if let why=Self.apart(best:best,from:stretch) { Text(why).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                }
                if !stretch.inMonth { Text("The darkest stretch this month has passed or falls just beyond it. Look ahead to plan it.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
            } else {
                Text("These nights have passed. Look ahead to the next new moon.").font(.caption).foregroundStyle(palette.muted)
            }
        }.frame(maxWidth:.infinity,alignment:.leading) }
    }
    /// The park's best night as the panel names it: on tonight's month, and on the month or stretch that holds it.
    private func panelBest(_ park:Park,_ data:Month)->Night? {
        let thisMonth=data.nights.contains { $0.id==data.tonight }
        return NightPlanner.best(model.nights(park,from:model.tonight(park),count:NightPlanner.horizon))
            .flatMap { best in thisMonth || (data.nights+data.stretch.nights).contains { $0.id==best.id } ? best : nil }
    }
    /// Why the park's best night is not in the ringed stretch, when it is not: the stretch keeps to
    /// nights a forecast reaches, or it is five nights in a row, which one fine night alone can outscore.
    /// A moon stretch counts the moonlight the score counts (`SkyConditions.scoredMoonlight`, which
    /// weighs when the Moon is up), while a score also counts what the night's clouds are known to be
    /// and the hours of true darkness.
    nonisolated static func apart(best:Night,from stretch:Stretch)->String? {
        guard !stretch.nights.contains(where:{ $0.id==best.id }) else { return nil }
        switch stretch.kind {
        case .best:
            return best.basis == .usual ? String(localized:"The stretch keeps to forecast nights; the best night lies beyond.")
                : String(localized:"The stretch is the best five nights in a row; one night alone scores higher.")
        case .moon:
            guard !stretch.nights.isEmpty else { return nil }
            // "This stretch", not "the ring": at accessibility sizes the month is a list with no ring.
            if best.basis != .usual { return String(localized:"This stretch has the least moonlight past the forecasts; the best night is one a forecast reaches.") }
            return best.score.cloudPoints == nil ? String(localized:"This stretch has the least moonlight; the score also counts the hours of true darkness.")
                : String(localized:"This stretch has the least moonlight; the score also counts usual clouds and the hours of true darkness.")
        }
    }
    /// How the ring was chosen, for the key: five nights in a row by score while forecasts reach them,
    /// else the least moonlight. Nil when the panel already says the stretch lies beyond the month.
    /// `list`: the accessibility-size list, which draws no ring and names the stretch on its nights.
    nonisolated static func stretchNote(_ stretch:Stretch,list:Bool=false)->String? {
        switch (stretch.kind,list) {
        case (.best,false): String(localized:"The ring marks the five nights in a row with the highest scores while forecasts reach them. A closure can still change the best choice.")
        case (.best,true): String(localized:"The best stretch is the five nights in a row with the highest scores while forecasts reach them. A closure can still change the best choice.")
        case (.moon,false): stretch.inMonth ? String(localized:"Past the forecasts, the ring marks the five nights with the least moonlight. Their clouds are not known yet.") : nil
        case (.moon,true): stretch.inMonth ? String(localized:"Past the forecasts, the darkest moon stretch is the five nights with the least moonlight. Their clouds are not known yet.") : nil
        }
    }
    /// The key says how this month's early looks treat their forecast (`EarlyLookNote`), from the
    /// half-filled nights shown, else from any night ahead: eased toward the usual clouds, or counted
    /// as it stands where the place has none for the month. `list`: the accessibility-size list, which
    /// draws no dots, fills or streaks: its rows say each night's score, basis and stretch in words.
    nonisolated static func legend(_ ahead:[Night],list:Bool=false)->String {
        if list { return String(localized:"Each night shows its darkness score, from 0 to 100, and what the score rests on. Nights in the stretch above say so. A meteor shower's peak or a lunar eclipse you can see is named under its night; neither changes the score.") }
        let early=ahead.filter { $0.basis.isEarlyLook }, note=EarlyLookNote(early.isEmpty ? ahead : early)
        let half=switch (note?.eased ?? true,note?.asItStands ?? false) {
        case (true,true): String(localized:"Solid: full forecast. Half-filled: an early look, the forecast eased toward the usual clouds, or counted as it stands where those are not known.")
        case (false,true): String(localized:"Solid: full forecast. Half-filled: an early look, the forecast counted as it stands.")
        default: String(localized:"Solid: full forecast. Half-filled: an early look, the forecast eased toward the usual clouds.")
        }
        return Sentences.join([String(localized:"The number under each night is its darkness score, from 0 to 100, and the dot grows with it. A cloud marks overcast skies. Past nights show their date alone. A small streak marks a meteor shower's peak, a shaded Moon a lunar eclipse you can see; neither changes the score."),half,UsualCloudsNote(ahead)?.hollow ?? ""])
    }
    /// The marks, with what this month's hollow nights rest on in their own words (`UsualCloudsNote`); past nights show their date alone, never hollow.
    /// The key stays one tap away under the month rather than a paragraph across it; the night cells
    /// and their VoiceOver labels already carry each night's own basis.
    /// `apartSaid`: the panel above already says why the best night lies outside the ring (`apart`),
    /// which is how the ring was chosen in that month's own terms, so the key leaves its stretch note out.
    @ViewBuilder private func legend(_ data:Month,apartSaid:Bool=false)->some View {
        DisclosureGroup(isExpanded:$legendShown) {
            VStack(alignment:.leading,spacing:8) {
                // What the number is, first; then the ring.
                let list=typeSize.isAccessibilitySize
                Text(Self.legend(data.nights.filter { $0.id>=data.tonight },list:list)).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                if !apartSaid, let note=Self.stretchNote(data.stretch,list:list) { Text(note).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                if access.differentiate && !list { Text(Sentences.join([NightMark.legend,String(localized:"A line through the date marks a night that has passed.")])).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
            }.padding(.top,6).frame(maxWidth:.infinity,alignment:.leading)
        } label:{
            Text("What the marks mean").font(.subheadline).foregroundStyle(palette.ink).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }
        .tint(palette.muted)
    }
    /// The chosen night beside the month: its breakdown, and the ways into that night (the park's
    /// page here or in a window of its own, and Calendar for nights still ahead).
    private func aside(_ night:Night)->some View {
        NightInspector(night:night,isTonight:night.id==model.tonight(night.park)) {
            ChosenNightActions(night:night,closure:model.closure(night.park)) {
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
    /// The five nights the ring marks.
    struct Stretch {
        enum Kind {
            /// The best five nights in a row by score, while a forecast (or an early look) reaches all five.
            case best
            /// Beyond the forecasts: the five nights with the least moonlight near a new moon.
            case moon
            var title:String { self == .best ? String(localized:"Best stretch") : String(localized:"Darkest moon stretch") }
            /// What VoiceOver adds to a ringed night.
            var spoken:String { self == .best ? String(localized:"In the best stretch") : String(localized:"In the darkest moon stretch") }
        }
        let kind:Kind
        let nights:ArraySlice<Night>
        /// False when the stretch shown is the next one, beyond this month.
        let inMonth:Bool
    }
    /// The ring, ignoring nights already past. While forecasts exist, it marks the five consecutive
    /// nights with the highest total score (earliest on a tie), so the ring and the numbers beside it
    /// always agree. Where no five forecast nights touch the month, it falls back to the five
    /// consecutive nights with the least moonlight the score counts (`SkyConditions.scoredMoonlight`,
    /// summed on a 0.001 grid); on a tie, the stretch holding the best of those nights
    /// (`NightPlanner.best`), then the least lit, then the earliest. Such a stretch only counts if it
    /// really sits near a new moon (some night under 12% lit), since late in a month the few left may
    /// be bright. When no moon stretch touches this month, the next one ahead is returned with `inMonth` false.
    static func stretch(_ nights:[Night],month:[Night],after tonight:Date)->Stretch {
        guard let first=month.first?.id,let last=month.last?.id else { return Stretch(kind:.moon,nights:[],inMonth:false) }
        let starts=nights.indices.filter { i in i+5<=nights.count && nights[i].id>=tonight }
        func touches(_ i:Int)->Bool { nights[i].id<=last && nights[i+4].id>=first }
        func total(_ i:Int)->Int { nights[i..<(i+5)].reduce(0) { $0+$1.score.value } }
        let forecast=starts.filter { i in touches(i) && nights[i..<(i+5)].allSatisfy { $0.basis != .usual } }
        if let best=forecast.max(by:{ a,b in total(a) != total(b) ? total(a)<total(b) : a>b }) { return Stretch(kind:.best,nights:nights[best..<(best+5)],inMonth:true) }
        func light(_ i:Int)->Double { NightPlanner.tieGrid(nights[i..<(i+5)].reduce(0) { $0+$1.sky.scoredMoonlight },0.001) }
        func lit(_ i:Int)->Double { nights[i..<(i+5)].reduce(0) { $0+$1.sky.moon.illumination } }
        func nearNew(_ i:Int)->Bool { nights[i..<(i+5)].contains { $0.sky.moon.illumination<0.12 } }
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
        if let best=darkest(starts.filter { touches($0) && nearNew($0) }) { return Stretch(kind:.moon,nights:nights[best..<(best+5)],inMonth:true) }
        guard let next=darkest(starts.filter { nights[$0+4].id>last && nearNew($0) }) else { return Stretch(kind:.moon,nights:[],inMonth:false) }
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
/// What a night chosen on the month offers, in its sheet and in the wide iPad's inspector alike: the
/// park's closure first (`ClosureLabel`, as on Best nights, the trip planner and a kept night), then
/// "I'm going", then the screen's ways into the night (`more`). A closure is never one step past the
/// commitment: a four-hour drive to a closed road is the worst thing a plan here can lead to.
struct ChosenNightActions<More: View>: View {
    let night:Night
    /// `PlanModel.closure` for the night's park, nil when its latest alerts name none.
    let closure:String?
    @ViewBuilder var more:More
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let closure { ClosureLabel(closure) }
            GoingButton(night:night,alignment:.leading)
            more
        }
    }
}
#Preview("Calendar") { NavigationStack { CalendarView() }.environment(PlanModel()).preferredColorScheme(.dark) }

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
                ScoreBreakdownView(night:n,isTonight:true,actions:AnyView(ChosenNightActions(night:n,closure:closure) {
                    NavigationLink { EmptyView() } label:{ Label("Open this night",systemImage:"arrow.up.right").frame(minHeight:30) }.secondaryAction()
                }))
            }
        }
    }.environment(m).preferredColorScheme(.dark)
}
/// The sheet's actions alone (they sit at the foot of the breakdown, below a preview's first screen).
@MainActor private func previewNightActions(closure:String?)->some View {
    let m=PlanModel()
    return Group {
        if let p=m.home {
            ChosenNightActions(night:m.night(p),closure:closure) { Button { } label:{ Label("Open this night",systemImage:"arrow.up.right") }.secondaryAction() }
        }
    }.padding(24).frame(width:402,alignment:.leading).background(.black).environment(m).preferredColorScheme(.dark)
}
#Preview("Night sheet") { previewNightSheet(closure:nil) }
#Preview("Night sheet • closure") { previewNightSheet(closure:previewClosure) }
#Preview("Night sheet actions • without and with a closure") { VStack(spacing:0) { previewNightActions(closure:nil); previewNightActions(closure:previewClosure) } }
#Preview("Night sheet actions • closure, AX5") { ScrollView { previewNightActions(closure:previewClosure) }.background(.black).dynamicTypeSize(.accessibility5) }
#Preview("Night sheet actions • closure, night vision") {
    previewNightActions(closure:previewClosure).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true))
}
#Preview("Night peek • closure") { let m=PlanModel();if let p=m.home { NightPeek(night:m.night(p),isTonight:true,closure:previewClosure).preferredColorScheme(.dark) } }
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
