import SwiftUI
import TipKit

/// True while a horizontal scrub is under way, so the page can hold still instead of drifting.
struct RiverScrubbingKey:PreferenceKey {
    static let defaultValue=false
    static func reduce(value:inout Bool,nextValue:()->Bool) { value = value || nextValue() }
}
/// Thirty nights as one flowing line. Drag across it (or swipe up/down with VoiceOver)
/// to scrub; the moon above the selected night morphs as you go. Nights without a full cloud
/// forecast are dashed (hollow beyond the forecast, half-filled for an early look), a small tick
/// marks where the forecast ends, and the best nights glow amber. Within the seven-day model
/// horizon a soft vertical glow behind each night spans the scores the clearest and cloudiest of
/// three forecast models would give, so uncertainty is something you can see, not a footnote.
/// The selected night's caption carries the meaning (date, score, what its clouds rest on); a
/// one-time tip explains the marks instead of a standing legend. The chosen night sits under a
/// small Liquid Glass lens that bends the river beneath it. While a finger scrubs, the lens grows
/// into a loupe lifted above the finger that shows the night's date and score (the finger covers
/// the date row), and the Moon steps beside it, since the page's gauge is usually scrolled away by
/// then (solid in night vision, under Reduce Transparency and Increase Contrast; hidden from
/// VoiceOver, which hears the river's value).
/// Without a long drag: VoiceOver and Voice Control adjust it a night at a time (activating it
/// says the night, never jumps to the middle one); with "prefers action slider alternative" or
/// Switch Control, previous and next night buttons sit under it; at accessibility sizes it becomes
/// the night in words with full-width previous and next night buttons, the best nights a button away.
struct TimeRiver: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.nyx) private var palette
    private var reduceTransparency: Bool { access.reduceTransparency }
    @MotionReduced private var reduceMotion: Bool
    @Environment(\.nyxAccess) private var access
    @Environment(\.locale) private var locale
    let nights: [Night]
    @Binding var selected: Date
    /// False when the river starts on a chosen night instead of tonight.
    var startsTonight=true
    /// Each night's forecast context, keyed by night; only `scoreRange` and `agreement` are drawn.
    var outlooks:[Date:NightOutlook]=[:]
    /// A visible eclipse or a notable shower's peak, drawn small above that night's point.
    var markers:[Date:WhatsUp.Events.Marker]=[:]
    /// Activating the river (VoiceOver double-tap, Voice Control "Tap River", Switch Control's
    /// select) opens the chosen night's breakdown when the page offers one; otherwise it is spoken.
    var open:((Night)->Void)?=nil
    /// While a finger scrubs, the night the page's heavier parts (its sky, the sky chapter) keep:
    /// set to the night the scrub began on, cleared when the finger lifts, so they change once, on
    /// release, rather than on every detent. Nil where nothing needs holding.
    var hold:Binding<Date?>?=nil
    /// The night whose basis and smoke the page already says in words above the river (a park page's
    /// `NightNotes`, for the night its dial shows): the caption under the river leaves those out for that
    /// night, so an early look or haze is said once. VoiceOver's value keeps them (`spokenValue`).
    var saidAbove:Date?=nil
    /// Whether the current drag is a horizontal scrub; reset by the system even when a drag is cancelled.
    @GestureState private var scrubbing: Bool?=nil
    /// Haptic ticks follow a person's choice, never a data refresh.
    @State private var detents=0
    /// Paces the Moon-haptics detents of a fast scrub that skips nights.
    @State private var pacer=RiverDetents()
    /// Counts a person's choices, so the Moon's texture follows a scrub once it settles.
    @State private var felt=0
    /// A scrub has chosen a night; the tip closes when the finger lifts, not under it.
    @State private var tipPending=false
    /// The night under an iPad's pointer, marked faintly before it is clicked.
    @State private var hovered: Int?
    /// The selected night's position; nil when it is not on the river, which then marks no night
    /// rather than pretending the first one is chosen.
    private var index:Int? { Self.index(of:selected,in:nights) }
    private var current:Night? { index.map { nights[$0] } }
    /// The three best nights, at least Good, receive the amber glow: by score, which beyond the
    /// forecast already counts the park's usual clouds, never a clear sky.
    private var peaks:Set<Int> { Set(peakOrder) }
    /// The pointer's night's ring: a step under the chosen night's full ink, and through night vision's
    /// red never under `line`'s 80% (`NyxPalette.legible`), as it marks a night.
    nonisolated static func hoverRing(_ palette:NyxPalette)->Double { palette.legible(0.7) }
    /// The night on the river that `date` falls in: its evening (`Park.evening`, noon of the same
    /// park-local day) matched against each night's own, so one calendar is made, not one per night.
    nonisolated static func index(of date:Date,in nights:[Night])->Int? {
        guard let park=nights.first?.park else { return nil }
        let evening=park.evening(date)
        return nights.firstIndex { $0.id==evening }
    }
    /// The (at most three) best nights at least Good, ranked as every best night is
    /// (`NightPlanner.best`: a night that counts no clouds after those that do), so "Best night"
    /// here is the calendar's, Siri's and a reminder's.
    nonisolated static func peaks(_ nights:[Night])->Set<Int> { Set(peakOrder(nights)) }
    /// The same nights, best first.
    nonisolated static func peakOrder(_ nights:[Night])->[Int] {
        Array(nights.indices.filter { nights[$0].score.value>=ScoreBand.good.minimum }.sorted { NightPlanner.better(nights[$0],nights[$1],closures:[:]) }.prefix(3))
    }
    private let inset=14.0, moonSize=30.0, lensSize=30.0
    /// The loupe while scrubbing: its size, its lift above the night's point, and how far it may
    /// rise above the river into the panel (over the eyebrow, never past the panel's padding).
    /// Its date and score follow Dynamic Type up to half again their size, and the loupe grows
    /// with them, so neither is clipped at AX5 (`loupeScale`); the lift grows too, so it still clears the finger.
    @ScaledMetric(relativeTo:.title2) private var loupeType=22.0
    private var loupeScale:Double { min(1.5,max(1,loupeType/22)) }
    private var loupeSize:Double { 56*loupeScale }
    private var loupeLift:Double { 34*loupeScale }
    private let loupeHeadroom=24.0
    /// The loupe is up: a horizontal scrub is under way (or a DEBUG capture holds it up).
    private var lifted:Bool { scrubbing==true || DebugScenario.isEnabled("loupe") }
    private var tip:RiverTip { RiverTip(hollow:UsualCloudsNote(nights)?.hollow,palette:palette) }
    private var tipShown:Bool { showsTip && !nights.isEmpty && !typeSize.isAccessibilitySize }
    /// While the tip is above the river the loupe may not rise into its arrow.
    private var tipHeadroom:Double? { tipShown && tip.shouldDisplay ? 0 : nil }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Eyebrow(text:startsTonight ? "The next 30 nights" : "30 nights from \(nights.first.map { $0.park.dayLabel($0.id) } ?? "")")
            // The tip stays readable through the first scrub (the loupe keeps below it, `tipHeadroom`), so
            // nothing under the finger moves; it closes once the scrub ends.
            if tipShown { TipView(tip,arrowEdge:.bottom).tipBackground(palette.panel).tint(palette.ink) }
            if nights.isEmpty {
                Text("No nights available").font(.subheadline).foregroundStyle(palette.muted)
            } else if typeSize.isAccessibilitySize {
                stepper
            } else {
                // The drawn river and the words under it are one element: VoiceOver reads the chosen
                // night once, as the river's value, and the visible summary lies inside that element
                // rather than on screen with none (the audit's "Potentially inaccessible text").
                VStack(alignment:.leading,spacing:14) {
                    river
                    summary
                }
                .accessibilityElement()
                .accessibilityLabel("Thirty-night darkness timeline")
                .accessibilityValue(spokenValue)
                .accessibilityHint("Moves one night at a time. An audio graph is available.")
                // An explicit activation, so a double-tap or "Tap River" says the night (or opens it) instead
                // of landing a tap on the middle of the river and choosing whichever night lies there.
                .accessibilityAction { activate() }
                .accessibilityInputLabels([Text("River"),Text("Nights"),Text("Timeline")])
                .modifier(RiverAccessibility(nights:nights,outlooks:outlooks,markers:markers,peaks:peakOrder,current:index,choose:choose))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: choose(index.map { $0+1 } ?? 0)
                    case .decrement: choose(index.map { $0-1 } ?? 0)
                    @unknown default: break
                    }
                }
                if access.preferSteps { stepButtons }
            }
            #if DEBUG
            // UI tests: activates the river as VoiceOver would (`accessibilityActivate`), not as a touch.
            if DebugScenario.isEnabled("activate-river") { Button { _=DebugAccessibility.activate(label:String(localized:"Thirty-night darkness timeline")) } label:{ Text(verbatim:"Activate the river") } }
            #endif
            // Shapes stand in for colour under Differentiate Without Color; they need their key.
            if access.differentiate && !typeSize.isAccessibilitySize { Text(Sentences.join([NightMark.legend,String(localized:"Small triangles beneath mark the three best nights.")])).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
        }
        .sensoryFeedback(.selection,trigger:detents)
        .onChange(of:scrubbing==true) { _,now in
            guard !now else { return }
            if tipPending { tipPending=false; tip.invalidate(reason:.actionPerformed) }
            // Released: the page's sky follows to the night the finger left, cross-fading on the shared spring.
            release()
        }
        .preference(key:RiverScrubbingKey.self,value:scrubbing==true)
        .restsDecoration(while:scrubbing==true)
        // Feel the Moon: once a scrub rests on a night, its Moon's phase as a short texture.
        .task(id:felt) {
            guard felt>0, MoonHaptics.enabled, let moon=current?.sky.moon else { return }
            try? await Task.sleep(for:.milliseconds(380))
            if !Task.isCancelled { MoonHaptics.shared.play(.moon(illumination:moon.illumination,waxing:moon.waxing,duration:0.6)) }
        }
    }

    private var river: some View {
        GeometryReader { proxy in
            let width=proxy.size.width
            ZStack(alignment:.topLeading) {
                // The selected night's hairline, from the Moon (or, while scrubbing, the loupe) down to
                // the date row: a shape rather than part of the drawing, so it travels and stretches
                // on the same spring as the loupe and never comes loose from it.
                if let current,let index {
                    let point=CGPoint(x:x(index,width:width),y:y(current.score.value,height:proxy.size.height))
                    let top=lifted ? Self.loupeBottom(loupeCenter(point,width:width,headroom:tipHeadroom),x:point.x,radius:loupeSize/2) : moonSize+2
                    let bottom=proxy.size.height-22+4
                    Rectangle().fill(palette.line).frame(width:0.6*palette.stroke,height:max(0,bottom-top))
                        .offset(x:point.x-0.3*palette.stroke,y:top).accessibilityHidden(true)
                }
                Canvas { context,size in draw(in:&context,size:size) }
                    .accessibilityHidden(true)
                if let current,let index {
                    let point=CGPoint(x:x(index,width:width),y:y(current.score.value,height:proxy.size.height))
                    let loupe=lifted ? loupeCenter(point,width:width,headroom:tipHeadroom) : point
                    let moon=lifted ? moonBeside(loupe,point:point,width:width) : CGPoint(x:point.x,y:moonSize/2)
                    let size=lifted ? loupeSize : lensSize
                    // The terminator sweeps night to night under the finger, as on the park's Moon.
                    FollowingMoon(geometry:MoonMoments.moon(for:current).geometry,animation:reduceMotion ? nil : lifted ? NyxMotion.tracking : NyxMotion.spring)
                        .frame(width:moonSize,height:moonSize)
                        .offset(x:moon.x-moonSize/2,y:moon.y-moonSize/2)
                        .accessibilityHidden(true)
                    lens(current,size:size).offset(x:loupe.x-size/2,y:loupe.y-size/2)
                }
            }
            .contentShape(Rectangle())
            // Scrub only on mostly-horizontal drags, so the page above still scrolls freely.
            .simultaneousGesture(DragGesture(minimumDistance:6).updating($scrubbing) { drag,state,_ in
                if state==nil { state=abs(drag.translation.width)>abs(drag.translation.height) }
            }.onChanged { drag in
                if scrubbing ?? (abs(drag.translation.width)>abs(drag.translation.height)) { choose(nearest(drag.location.x,width:width),scrub:true) }
            })
            .onTapGesture { location in choose(nearest(location.x,width:width)) }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): let i=nearest(location.x,width:width); hovered=nights.indices.contains(i) ? i : nil
                case .ended: hovered=nil
                }
            }
        }
        .frame(height:150)
        // The loupe grows and settles on the shared spring; under Reduce Motion it simply changes size.
        .animation(reduceMotion ? nil : NyxMotion.spring,value:lifted)
    }

    /// The selected night in words: its date and score, then what the score rests on. Read as the
    /// river's value: hidden itself, but inside the river's element, so it is never text on screen
    /// with no element.
    private var summary: some View {
        VStack(alignment:.leading,spacing:4) {
            if let current {
                HStack(alignment:.firstTextBaseline) {
                    Text(current.park.dayLabel(current.id)).font(.subheadline)
                    Spacer(minLength:8)
                    Text("\(current.score.value)").scoreNumeral(.title3,accent:palette.accent).contentTransition(.counting(Double(current.score.value),reduced:reduceMotion))
                    Text(current.score.band.label).bandWord(.subheadline,ink:palette.ink)
                }
                // Nothing left to say once the page has said it (an early look, said above): no empty line.
                let line=caption(current,basis:current.id != saidAbove)
                if !line.isEmpty {
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        if let marker=markers[current.id] { SkyGlyph(SkyGlyph.Kind(marker.glyph),color:palette.accent).frame(width:12,height:12) }
                        Text(line).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
        }.accessibilityHidden(true)
    }
    /// "No cloud forecast yet" ("Moon and darkness only" for a night that counts no clouds), "Early
    /// look", "Cloud forecast · models range 62–88", then a shower or an eclipse. At accessibility sizes each part takes a line of its own (`separator: "\n"`) and
    /// the range is the shorter "models 62–88", which fits one line at AX5 on a 6.3-inch iPhone, so
    /// it is read as one phrase (`lineCaptionView`). Without `basis` (`saidAbove`), an early look, a
    /// missing forecast and smoke are left out; a full forecast is still named, being no caveat.
    func caption(_ night:Night,separator:String=" · ",basis:Bool=true)->String {
        var parts=basis ? [night.standaloneBasisLabel ?? String(localized:"Cloud forecast")]+[night.smokeLabel].compactMap { $0 }
            : night.basis == .forecast ? [String(localized:"Cloud forecast")] : []
        if let outlook=outlooks[night.id], outlook.agreement.map({ $0.band != .agree }) == true, let range=outlook.scoreRange, range.upperBound>range.lowerBound {
            parts.append(separator == "\n" ? String(localized:"models \(range.lowerBound)–\(range.upperBound)") : String(localized:"models range \(range.lowerBound)–\(range.upperBound)"))
        }
        if let marker=markers[night.id] { parts.append(marker.name) }
        return parts.joined(separator:separator)
    }
    /// The scrub position: a small lens of Liquid Glass over the chosen night, which bends the river
    /// under it. While scrubbing it is a 56 pt loupe naming the night under the finger (its short
    /// date, "Fri 16") above its score in light serif, on glass tinted like the panel so both keep
    /// their contrast over the river. Solid panel colour where glass would cost legibility or is unwanted.
    @ViewBuilder private func lens(_ night:Night,size:Double)->some View {
        let solid=NyxGlass<Circle>.solid(palette,reduceTransparency:reduceTransparency)
        ZStack {
            if lifted {
                VStack(spacing:1) {
                    // The finger covers the date row; the loupe carries the night's date above it.
                    Text(Self.loupeDate(night.id,locale:locale,timeZone:night.park.timeZone)).font(.system(size:10*loupeScale,weight:.semibold)).monospacedDigit()
                        .foregroundStyle(palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                    // The score's own numeral; Bold Text draws its next weight up, as the strokes follow it.
                    Text(night.score.value,format:.number).scoreNumeral(size:22*loupeScale,accent:palette.accent)
                        .contentTransition(.counting(Double(night.score.value),reduced:reduceMotion))
                }.transition(.opacity)
            }
        }
        .frame(width:size,height:size)
        .modifier(LoupeSurface(solid:solid,lifted:lifted))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    /// The loupe's date: the weekday and day in the reader's language, in the park's own time zone
    /// and the Gregorian calendar of the labels beside it (`Park.nightStyle`) ("Fri 16", "vie 16"). Always the date, never "Tonight", so it reads the same on every night.
    nonisolated static func loupeDate(_ date:Date,locale:Locale,timeZone:TimeZone)->String {
        date.formatted(Park.nightStyle(timeZone:timeZone,locale:locale).weekday(.abbreviated).day())
    }
    /// An axis tick: the month and day in the reader's language and the park's time zone ("Nov 8", "8 nov").
    nonisolated static func tickDate(_ date:Date,locale:Locale,timeZone:TimeZone)->String {
        date.formatted(Park.nightStyle(timeZone:timeZone,locale:locale).month(.abbreviated).day())
    }
    /// Where the loupe sits: lifted above the night's point, kept inside the river's width and at
    /// most `headroom` (`loupeHeadroom` by default) above it (a Pristine night near the top lifts
    /// less, never out of the panel, and not at all into the tip's arrow while the tip shows).
    func loupeCenter(_ point:CGPoint,width:Double,headroom:Double?=nil)->CGPoint {
        CGPoint(x:min(max(point.x,loupeSize/2),width-loupeSize/2),y:max(point.y-loupeLift,loupeSize/2-(headroom ?? loupeHeadroom)))
    }
    /// The hairline's top under the loupe: the circle's own lower edge above the night, which at the
    /// first and last nights (the loupe held inside the river) is off the circle's lowest point.
    static func loupeBottom(_ loupe:CGPoint,x:Double,radius:Double)->Double {
        let dx=x-loupe.x
        return loupe.y+(abs(dx)<radius ? (radius*radius-dx*dx).squareRoot() : 0)
    }
    /// The Moon while scrubbing keeps its own row above the river (y 0 to `moonSize`, above every
    /// night's mark), so it never covers the nights being scrubbed. Only when the loupe rises into
    /// that row does the Moon step beside it, toward the middle of the river, so the loupe never
    /// covers it either and the phase still morphs night by night.
    func moonBeside(_ loupe:CGPoint,point:CGPoint,width:Double)->CGPoint {
        let row=moonSize/2
        guard loupe.y-loupeSize/2<moonSize+4 else { return CGPoint(x:min(max(point.x,moonSize/2),width-moonSize/2),y:row) }
        let gap=loupeSize/2+6+moonSize/2
        return CGPoint(x:point.x<width/2 ? loupe.x+gap : loupe.x-gap,y:row)
    }
    /// Previous and next night, for anyone who prefers buttons to a long drag: side by side, or one
    /// above the other at accessibility sizes, each the full width and at least 44 pt tall. Starlight
    /// glass (`secondaryAction`): amber is the score's. Each step is a detent, as a scrub's is.
    private var stepButtons: some View {
        let layout=typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:12))
        return layout {
            let first=(index ?? 0)<=0, last=(index ?? nights.count)>=nights.count-1
            Button { choose((index ?? 1)-1) } label:{ stepLabel("Previous night",systemImage:"chevron.backward",disabled:first) }
                .disabled(first)
            Button { choose((index ?? -1)+1) } label:{ stepLabel("Next night",systemImage:"chevron.forward",disabled:last) }
                .disabled(last)
        }
        .secondaryAction().font(.subheadline.weight(.medium))
        .accessibilityElement(children:.contain)
    }
    /// At accessibility sizes the words alone, wrapping: a glyph would take a column of its own. A
    /// step that cannot be taken (before tonight, past the last night) is set in the muted ink, so it reads
    /// as such on glass too and keeps its contrast in night vision and on iOS 27's dimmer disabled glass,
    /// where a faded label did not.
    @ViewBuilder private func stepLabel(_ title:LocalizedStringKey,systemImage:String,disabled:Bool)->some View {
        Group {
            if typeSize.isAccessibilitySize { Text(title).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true) }
            else { Label(title,systemImage:systemImage) }
        }.frame(maxWidth:.infinity,minHeight:44).foregroundStyle(disabled ? palette.muted : palette.ink)
    }
    /// The river's default action: the chosen night opens, or is spoken.
    private func activate() {
        if let current, let open { open(current); return }
        AccessibilityNotification.Announcement(spokenValue).post()
    }
    /// At accessibility text sizes the drawn river gives way to the night in words: the date, the
    /// score as a large numeral with its band, then what the score rests on, a part to a line; under it
    /// full-width previous and next night buttons (`stepButtons`, which scale with the text, as a
    /// stock stepper's fixed − and + do not) and buttons to the best night and the next of the best
    /// (the glow they replace is not drawn here). VoiceOver hears the words as one adjustable element,
    /// "Selected night", swiped up or down a night at a time, with the best nights as its actions.
    private var stepper: some View {
        VStack(alignment:.leading,spacing:12) {
            if let current {
                VStack(alignment:.leading,spacing:6) {
                    Text(current.park.dayLabel(current.id)).font(.headline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                    ViewThatFits(in:.horizontal) {
                        HStack(alignment:.firstTextBaseline,spacing:10) { stepperScore(current) }
                        VStack(alignment:.leading,spacing:2) { stepperScore(current) }
                    }
                    let lines=caption(current,separator:"\n",basis:current.id != saidAbove)
                    if !lines.isEmpty { lineCaptionView(lines) }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .accessibilityElement(children:.ignore)
                .accessibilityLabel("Selected night").accessibilityValue(spokenValue).accessibilityHint("Moves one night at a time.")
                .accessibilityInputLabels([Text("Night"),Text("Selected night")])
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: choose(index.map { $0+1 } ?? 0)
                    case .decrement: choose(index.map { $0-1 } ?? 0)
                    @unknown default: break
                    }
                }
                .modifier(RiverAccessibility(nights:nights,outlooks:outlooks,markers:markers,peaks:peakOrder,current:index,choose:choose))
            }
            stepButtons
            // The best nights are a button away for sighted readers too (VoiceOver has them as actions).
            if let best=peakOrder.first {
                VStack(alignment:.leading,spacing:10) {
                    Button { choose(best) } label:{ bestLabel("Best night") }
                        .disabled(index==best)
                    if peakOrder.count>1 {
                        Button { if let next=Self.nextPeak(peaks:peakOrder,current:index) { choose(next) } } label:{ bestLabel("Next of the best nights") }
                    }
                }
                .secondaryAction().font(.subheadline.weight(.medium))
            }
        }
    }
    /// Words alone: at these sizes a glyph would take a column of its own.
    private func bestLabel(_ title:LocalizedStringKey)->some View {
        Text(title).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,minHeight:44)
    }
    /// The large-text caption, a part to a line: each part on one line whenever it fits, so a phrase
    /// such as "models 55–83" is never split; a part too long for the width wraps within itself,
    /// with its figures kept to the word before them (`lineCaption`).
    private func lineCaptionView(_ text:String)->some View {
        VStack(alignment:.leading,spacing:0) {
            ForEach(Array(text.components(separatedBy:"\n").enumerated()),id:\.offset) { _,line in
                ViewThatFits(in:.horizontal) {
                    Text(verbatim:line).lineLimit(1)
                    Text(verbatim:Self.lineCaption(line)).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
        .font(.caption).foregroundStyle(palette.muted).frame(maxWidth:.infinity,alignment:.leading).accessibilityHidden(true)
    }
    /// A caption a part to a line, with each number kept to the word before it ("range 55–83"), so a
    /// line that must wrap never leaves the figures on their own.
    nonisolated static func lineCaption(_ text:String)->String {
        text.replacingOccurrences(of:" (?=[0-9])",with:"\u{00A0}",options:.regularExpression)
    }
    /// The next of the best nights in date order after the one shown, wrapping to the first; the
    /// first when none is chosen.
    nonisolated static func nextPeak(peaks:[Int],current:Int?)->Int? {
        let ordered=peaks.sorted()
        return ordered.first(where:{ $0>(current ?? -1) }) ?? ordered.first
    }
    @ViewBuilder private func stepperScore(_ night:Night)->some View {
        Text(night.score.value,format:.number).scoreNumeral(.largeTitle,accent:palette.accent)
            .contentTransition(.counting(Double(night.score.value),reduced:reduceMotion))
        Text(night.score.band.label).bandWord(.title3,ink:palette.ink).fixedSize(horizontal:false,vertical:true)
    }

    private var spokenValue: String {
        guard let current else { return String(localized:"No nights available") }
        return Self.spokenValue(summary:current.spokenSummary(.river),agreement:agreementSpoken(current),marker:markers[current.id]?.name)
    }
    /// The night, then whether the models agree, then its sky event, each sentence closed once: the
    /// summary already ends in its own full stop ("Includes cloud forecast."), and Japanese in "。".
    nonisolated static func spokenValue(summary:String,agreement:String?,marker:String?,language:String=Sentences.language)->String {
        Sentences.join([summary,agreement ?? "",marker.map { Sentences.end($0,language:language) } ?? ""],language:language)
    }
    private func agreementSpoken(_ night:Night)->String? {
        guard let outlook=outlooks[night.id], let agreement=outlook.agreement else { return nil }
        guard agreement.band != .agree else { return String(localized:"Forecast models agree.") }
        // Models that differ on the clouds can still give one score when another cap (the Moon, sky
        // glow) holds the night lower: then the clouds are what differ, and the river says so.
        guard let range=outlook.scoreRange, range.upperBound>range.lowerBound else { return agreement.sentence(tonight:false) }
        return agreement.band == .roughly ? String(localized:"Forecast models roughly agree; the score could be \(range.lowerBound) to \(range.upperBound).")
            : String(localized:"Forecast models disagree; the score could be \(range.lowerBound) to \(range.upperBound).")
    }
    private var showsTip:Bool { DebugScenario.screen == nil || DebugScenario.isEnabled("river-tip") }
    /// The glowing nights, best first.
    private var peakOrder:[Int] { Self.peakOrder(nights) }

    /// A score's height on the river, as `draw` places it.
    private func y(_ score:Int,height:Double)->Double {
        let top=moonSize+lensSize/2+4, bottom=height-22
        return bottom-(bottom-top)*Double(score)/100
    }
    private func x(_ i:Int,width:Double)->Double {
        guard nights.count>1 else { return width/2 }
        return inset+Double(i)*(width-2*inset)/Double(nights.count-1)
    }
    private func nearest(_ location:Double,width:Double)->Int {
        let span=width-2*inset
        guard nights.count>1, span>0 else { return 0 }
        return Int(((location-inset)/(span/Double(nights.count-1))).rounded())
    }
    /// `scrub`: chosen by a finger dragging along the river. The loupe, hairline and Moon then follow
    /// on the quick tracking spring, and the page's sky holds its night until release (`hold`); a tap,
    /// a step or VoiceOver moves everything on the shared spring.
    private func choose(_ value:Int) { choose(value,scrub:false) }
    private func choose(_ value:Int,scrub:Bool) {
        guard nights.indices.contains(value), value != index else { return }
        let from=index
        if scrub, let hold, hold.wrappedValue == nil { hold.wrappedValue=selected }
        withAnimation(reduceMotion ? nil : scrub ? NyxMotion.tracking : NyxMotion.spring) { selected=nights[value].id }
        // The detent sharpens with the night's score where Core Haptics can say so. A fast scrub that
        // skips nights feels each one it crossed (at most three, 40 ms apart); a tap, a step or
        // VoiceOver's adjustment is one choice and one detent.
        if MoonHaptics.enabled {
            let crossed=scrubbing==true ? RiverDetents.crossed(from:from,to:value) : [value]
            pacer.play(crossed.map { nights[$0].score.value })
        } else { detents+=1 }
        felt+=1
        if scrubbing==true { tipPending=true } else { tip.invalidate(reason:.actionPerformed) }
    }

    /// The page's sky follows the river again (`hold`), on the shared spring.
    private func release() {
        guard let hold, hold.wrappedValue != nil else { return }
        withAnimation(reduceMotion ? nil : NyxMotion.spring) { hold.wrappedValue=nil }
    }

    private func draw(in context:inout GraphicsContext,size:CGSize) {
        // Read once per drawing, not once per night: each is a search of the thirty nights.
        let index=self.index, peaks=self.peaks
        let calendar=nights.first?.park.calendar
        // The highest mark's lens stays clear of the Moon's row above it.
        let top=moonSize+lensSize/2+4, bottom=size.height-22, span=bottom-top
        func point(_ i:Int)->CGPoint { CGPoint(x:x(i,width:size.width),y:bottom-span*Double(nights[i].score.value)/100) }
        let lastForecast=nights.lastIndex { $0.score.hasForecast }

        // The selected night's hairline is a shape beneath this drawing (see `river`).

        // The pointer's night, a fainter hairline and ring than the chosen one.
        if let hovered, hovered != index, nights.indices.contains(hovered) {
            let p=point(hovered)
            var hairline=Path(); hairline.move(to:CGPoint(x:p.x,y:moonSize+8)); hairline.addLine(to:CGPoint(x:p.x,y:bottom+4))
            context.stroke(hairline,with:.color(palette.line),style:StrokeStyle(lineWidth:0.6*palette.stroke,dash:[2,3]))
            context.stroke(Path(ellipseIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12)),with:.color(palette.ink.opacity(TimeRiver.hoverRing(palette))),lineWidth:0.9*palette.stroke)
        }
        // A smooth river through every night; the forecast-free stretch is dashed.
        func river(_ range:ClosedRange<Int>)->Path {
            var path=Path(); path.move(to:point(range.lowerBound))
            for i in range.dropFirst() {
                let a=point(i-1), b=point(i), mid=(a.x+b.x)/2
                path.addCurve(to:b,control1:CGPoint(x:mid,y:a.y),control2:CGPoint(x:mid,y:b.y))
            }
            return path
        }
        let all=river(0...(nights.count-1))
        var fill=all; fill.addLine(to:CGPoint(x:point(nights.count-1).x,y:bottom)); fill.addLine(to:CGPoint(x:point(0).x,y:bottom)); fill.closeSubpath()
        context.fill(fill,with:.linearGradient(Gradient(colors:[palette.accent.opacity(0.18),palette.accent.opacity(0)]),startPoint:CGPoint(x:0,y:top),endPoint:CGPoint(x:0,y:bottom)))
        if let lastForecast, lastForecast>0 { context.stroke(river(0...lastForecast),with:.color(palette.accent),style:StrokeStyle(lineWidth:1.6*palette.stroke,lineCap:.round)) }
        let dashedStart=(lastForecast ?? -1)+1
        if dashedStart<nights.count {
            context.stroke(river(max(0,dashedStart-1)...(nights.count-1)),with:.color(palette.accent.opacity(palette.legible(0.55))),style:StrokeStyle(lineWidth:1.1*palette.stroke,lineCap:.round,dash:[3,4]))
        }

        // Model spread: a soft vertical glow from the cloudiest model's score to the clearest's,
        // brightest in the middle and fading at both ends, so it reads as a range, not a glyph.
        context.drawLayer { glow in
            glow.addFilter(.blur(radius:1.5))
            for i in nights.indices {
                guard let range=outlooks[nights[i].id]?.scoreRange, range.upperBound>range.lowerBound else { continue }
                let cx=x(i,width:size.width)
                let upper=bottom-span*Double(range.upperBound)/100-4, lower=bottom-span*Double(range.lowerBound)/100+4
                let strength=palette.highContrast ? 0.45 : 0.26
                glow.fill(Path(roundedRect:CGRect(x:cx-4,y:upper,width:8,height:lower-upper),cornerRadius:4),
                          with:.linearGradient(Gradient(stops:[.init(color:palette.ink.opacity(0),location:0),.init(color:palette.ink.opacity(strength),location:0.3),.init(color:palette.ink.opacity(strength),location:0.7),.init(color:palette.ink.opacity(0),location:1)]),
                                               startPoint:CGPoint(x:cx,y:upper),endPoint:CGPoint(x:cx,y:lower)))
            }
        }
        // Where the cloud forecast ends: a quiet tick between the last forecast night and the first without.
        if let lastForecast, lastForecast<nights.count-1 {
            let fx=(x(lastForecast,width:size.width)+x(lastForecast+1,width:size.width))/2
            var tick=Path(); tick.move(to:CGPoint(x:fx,y:top+4)); tick.addLine(to:CGPoint(x:fx,y:bottom))
            context.stroke(tick,with:.color(palette.ink.opacity(palette.legible(palette.highContrast ? 0.6 : 0.3))),style:StrokeStyle(lineWidth:0.7*palette.stroke,dash:[1,3]))
            let label=context.resolve(Text("forecast ends").font(.caption2).foregroundStyle(palette.muted))
            let measured=label.measure(in:size)
            // Beside the tick, not touching it: the dashes are a hairline, the gap is what reads.
            let half=measured.width/2
            func clamped(_ center:Double)->Double { min(max(center,half),size.width-half) }
            var lx=clamped(fx+7+half)
            // The chosen night's hairline runs down through this row: when it would cross the words,
            // they go on the tick's other side, or, with no room there, just past the hairline.
            if let index {
                let stem=x(index,width:size.width)
                func crosses(_ center:Double)->Bool { abs(stem-center)<half+3 }
                if crosses(lx) { lx=fx-7-2*half>=0 && !crosses(fx-7-half) ? fx-7-half : clamped(max(stem,fx)+7+half) }
            }
            // How far each night's mark reaches: the chosen one is under its lens, a shower's streak stands over its own.
            let marks=nights.indices.map { i in (point:point(i),rise:i==index ? lensSize/2 : markers[nights[i].id] != nil ? 21 : 5,fall:i==index ? lensSize/2 : 5) }
            let atHead=TimeRiver.forecastEndsAtHead(marks,x:lx,half:half,height:measured.height,top:top,bottom:bottom)
            context.draw(label,at:CGPoint(x:lx,y:atHead ? top+4+measured.height/2 : bottom-measured.height/2-2))
        }

        // Thirty nights stand about 11 pt apart on a phone: the floor that keeps an unfilled mark's
        // half fill readable (`NightMark.draw`) stops short of the neighbouring marks, so the river
        // between them still shows under Bold Text and Increase Contrast.
        let pitch=nights.count>1 ? abs(x(1,width:size.width)-x(0,width:size.width)) : size.width
        let floor=min(NightMark.unfilledFloor(stroke:palette.stroke),max(2.4,pitch*0.28))
        for i in nights.indices {
            let p=point(i), night=nights[i]
            if peaks.contains(i) {
                context.fill(Path(ellipseIn:CGRect(x:p.x-12,y:p.y-12,width:24,height:24)),with:.radialGradient(Gradient(colors:[palette.accent.opacity(0.45*access.glow),palette.accent.opacity(0)]),center:p,startRadius:0,endRadius:12))
                // A glow is only light; a small caret beneath says "best" in shape as well (rings
                // would overlap on neighbouring nights).
                if access.differentiate {
                    var caret=Path(); caret.move(to:CGPoint(x:p.x,y:p.y+8)); caret.addLine(to:CGPoint(x:p.x-3.5,y:p.y+13)); caret.addLine(to:CGPoint(x:p.x+3.5,y:p.y+13)); caret.closeSubpath()
                    context.fill(caret,with:.color(palette.ink.opacity(0.85)))
                }
            }
            // The selected night's mark is named under the river instead, clear of its Moon.
            if let marker=markers[night.id], i != index {
                SkyGlyph.draw(SkyGlyph.Kind(marker.glyph),in:&context,rect:CGRect(x:p.x-5,y:p.y-21,width:10,height:10),color:palette.ink)
            }
            let r=i==index ? 5.0 : 2.4
            let mark=NightMark.mark(night,differentiate:access.differentiate)
            mark.draw(in:&context,center:p,radius:r,fill:night.basis.fill,color:palette.accent,fillOpacity:1,stroke:palette.stroke,minimumRadius:i==index ? nil : floor,hollowBackground:.black)
        }

        // Sparse date labels: the selected night first, then the first night, then the first night
        // of each week, each with its month ("Nov 8"), so a tick across a month's end is never read
        // as this month's. A label that would touch one already placed is left out.
        var placed:[CGRect]=[]
        let weekStarts=calendar.map { calendar in nights.indices.filter { calendar.component(.weekday,from:nights[$0].id)==calendar.firstWeekday } } ?? []
        for i in [index].compactMap({ $0 })+[0]+weekStarts {
            let label=i==0 && startsTonight ? String(localized:"Tonight") : i==0 ? nights[i].park.dayLabel(nights[i].id) : Self.tickDate(nights[i].id,locale:locale,timeZone:nights[i].park.timeZone)
            let text=context.resolve(Text(label).font(.caption2.weight(i==index ? .semibold : .regular)).foregroundStyle(i==index ? palette.ink : palette.muted))
            let measured=text.measure(in:size)
            let cx=min(max(x(i,width:size.width),measured.width/2),size.width-measured.width/2)
            let frame=CGRect(x:cx-measured.width/2-3,y:size.height-measured.height,width:measured.width+6,height:measured.height)
            guard !placed.contains(where:{ $0.intersects(frame) }) else { continue }
            placed.append(frame)
            context.draw(text,at:CGPoint(x:cx,y:size.height-measured.height/2))
        }
    }
}
/// The river's VoiceOver extras: its Audio Graph, jumps to the best nights (a rotor needs one
/// element per entry, and the river is one element, so these are actions), and Feel the Moon.
private struct RiverAccessibility: ViewModifier {
    let nights:[Night]
    let outlooks:[Date:NightOutlook]
    let markers:[Date:WhatsUp.Events.Marker]
    /// Best first.
    let peaks:[Int]
    let current:Int?
    let choose:(Int)->Void
    func body(content:Content)->some View {
        let nights=nights, outlooks=outlooks, events=markers.mapValues(\.name)
        let title=String(localized:"Darkness score, \(nights.count) nights")
        content
            .nightChart { NightChart.nights(nights,title:title,outlooks:outlooks,events:events) }
            .accessibilityActions {
                if let best=peaks.first { Button("Best night") { choose(best) } }
                if peaks.count>1 {
                    Button("Next of the best nights") {
                        // The best nights in date order, starting after the one shown.
                        if let next=TimeRiver.nextPeak(peaks:peaks,current:current) { choose(next) }
                    }
                }
                if MoonHaptics.enabled, let current, nights.indices.contains(current) {
                    Button("Feel the Moon") { let moon=nights[current].sky.moon; MoonHaptics.shared.play(.moon(illumination:moon.illumination,waxing:moon.waxing)) }
                }
            }
    }
}
#Preview("River") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();TimeRiver(nights:m.nights(p,from:.now,count:30),selected:.constant(m.tonight(p))).padding().background(.black) } }
#Preview("River • AX5") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();ScrollView { TimeRiver(nights:m.nights(p,from:.now,count:30),selected:.constant(m.tonight(p))).padding() }.dynamicTypeSize(.accessibility5).background(.black) } }
#Preview("River • AX5 • night vision") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();ScrollView { TimeRiver(nights:m.nights(p,from:.now,count:30),selected:.constant(m.tonight(p))).padding() }.dynamicTypeSize(.accessibility5).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).background(.black) } }
#Preview("River • Steps") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();TimeRiver(nights:m.nights(p,from:.now,count:30),selected:.constant(m.tonight(p))).padding().environment(\.nyxAccess,NyxAccess(preferSteps:true)).background(.black) } }
#Preview("River • Night vision") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();TimeRiver(nights:m.nights(p,from:.now,count:30),selected:.constant(m.tonight(p))).padding().environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).background(.black) } }
#Preview("River • Loupe") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();VStack(spacing:24) { LoupePreview(night:m.night(p),solid:false);LoupePreview(night:m.night(p),solid:true) }.padding(40).background(NyxPalette.indigo) } }
#Preview("River • Loupe • AX5") { if let p=try? ParkData.load().first(where:{$0.id=="jotr"}) { let m=PlanModel();HStack(spacing:24) { LoupePreview(night:m.night(p),solid:false);LoupePreview(night:m.night(p),solid:true) }.dynamicTypeSize(.accessibility5).padding(40).background(.black) } }
#Preview("Empty river") { TimeRiver(nights:[],selected:.constant(.now)).padding().background(.black) }
#if DEBUG
/// The river route's own selection, so a scrub, a step or an activation can move it (or not) as in a park page.
struct DebugRiverHost: View {
    let nights:[Night]
    @State var start:Date
    var outlooks:[Date:NightOutlook]=[:]
    var markers:[Date:WhatsUp.Events.Marker]=[:]
    var body: some View { TimeRiver(nights:nights,selected:$start,outlooks:outlooks,markers:markers) }
}
#endif
/// The loupe's surface: panel-tinted, interactive Liquid Glass (the small lens is clear glass that
/// bends the river), or under night vision, Reduce Transparency and Increase Contrast a solid
/// panel fill that grows the same way, opaque while lifted so the numeral keeps 4.5:1. Its rim is
/// starlight: the lens is the control, the amber numeral inside it the score.
private struct LoupeSurface: ViewModifier {
    @Environment(\.nyx) private var palette
    let solid:Bool
    let lifted:Bool
    @ViewBuilder func body(content:Content)->some View {
        if solid {
            content.background(Circle().fill(lifted ? palette.panel : palette.panel.opacity(0.35)))
                .overlay(Circle().strokeBorder(palette.ink,lineWidth:1.2*palette.stroke))
        } else {
            content.glassEffect(lifted ? Glass.regular.tint(palette.panel.opacity(0.7)).interactive() : Glass.regular.interactive(),in:.circle)
                .overlay(Circle().strokeBorder(palette.ink.opacity(0.55),lineWidth:0.8*palette.stroke))
        }
    }
}
/// The detents a fast scrub plays: one per night crossed, at most three per change (evenly
/// spaced, ending on the night chosen), each at least 40 ms after the last so they stay distinct.
@MainActor final class RiverDetents {
    private var last:ContinuousClock.Instant?
    private var pending:Task<Void,Never>?
    nonisolated static let maximum=3
    static let spacing=Duration.milliseconds(40)
    /// The nights to tick between `from` (exclusive) and `to` (inclusive), in order.
    nonisolated static func crossed(from:Int?,to:Int)->[Int] {
        guard let from, from != to else { return [to] }
        let n=abs(to-from), k=min(maximum,n), sign=to>from ? 1 : -1
        return (1...k).map { j in from+sign*Int((Double(n)*Double(j)/Double(k)).rounded()) }
    }
    func play(_ scores:[Int]) {
        pending?.cancel()
        pending=Task { @MainActor [weak self] in
            for score in scores {
                guard let self, !Task.isCancelled else { return }
                if let last=self.last {
                    let wait=last+Self.spacing-ContinuousClock.now
                    if wait>Duration.zero { try? await Task.sleep(for:wait) }
                }
                if Task.isCancelled { return }
                MoonHaptics.shared.detent(score:score)
                self.last=ContinuousClock.now
            }
        }
    }
}
/// The loupe alone, glass and solid, for previews.
private struct LoupePreview: View {
    @Environment(\.nyx) private var palette
    /// The river's own scale (`TimeRiver.loupeScale`): up to half again at the largest sizes.
    @ScaledMetric(relativeTo:.title2) private var loupeType=22.0
    let night:Night
    let solid:Bool
    var body: some View {
        let scale=min(1.5,max(1,loupeType/22))
        VStack(spacing:1) {
            Text(TimeRiver.loupeDate(night.id,locale:.current,timeZone:night.park.timeZone)).font(.system(size:10*scale,weight:.semibold)).monospacedDigit().foregroundStyle(palette.muted)
            Text(night.score.value,format:.number).scoreNumeral(size:22*scale,accent:palette.accent)
        }.frame(width:56*scale,height:56*scale).modifier(LoupeSurface(solid:solid,lifted:true))
    }
}
/// The river explains itself once, then gets out of the way: it closes after the first scrub.
struct RiverTip: Tip {
    /// What the river's hollow nights rest on (`UsualCloudsNote.hollow`); nil when none is hollow.
    var hollow: String?=nil
    /// Its words take the palette's colours: TipKit's own grey fell under 3:1 in night vision.
    var palette=NyxPalette(nightVision:false,highContrast:false)
    var title: Text { Text("Drag along the nights").foregroundStyle(palette.ink) }
    var message: Text? { Text(Self.message(hollow:hollow)).foregroundStyle(palette.muted) }
    nonisolated static func message(hollow:String?)->String {
        Sentences.join([hollow ?? "",String(localized:"Half-filled nights are an early look: a forecast several days ahead, mixed with the usual clouds. The soft glow shows the range of scores from three forecast models.")])
    }
    var image: Image? { Image(systemName:"hand.draw") }
}
extension TimeRiver {
    /// Where "forecast ends" stands beside its tick: at the foot, or at the head where low nights run through
    /// the words at the foot and the head is clear. Where neither is, the foot, as before. `rise` and `fall`:
    /// how far a night's mark reaches above and below its point.
    nonisolated static func forecastEndsAtHead(_ marks:[(point:CGPoint,rise:Double,fall:Double)],x:Double,half:Double,height:Double,top:Double,bottom:Double)->Bool {
        let near=marks.filter { abs($0.point.x-x)<half+max(8,$0.fall) }
        func meets(_ upper:Double,_ lower:Double)->Bool { near.contains { $0.point.y+$0.fall>upper && $0.point.y-$0.rise<lower } }
        return meets(bottom-height-2,bottom-2) && !meets(top+4,top+4+height)
    }
}
