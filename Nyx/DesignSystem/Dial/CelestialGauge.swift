import SwiftUI
import QuartzCore

/// The Darkness Score as an instrument. The first time a park, night and score is shown in a
/// session the score counts up like an odometer: a decaying spring, fast at first and settling
/// slowly over the last few points, with the arc leading the numeral by about 80 ms and a medium
/// tick at 70 and 90. Then, in order: the final digit, the band word and a light tick arrive
/// together, and a moment later the forecast models' range fades in along the track. The word is
/// never shown beside a number still counting, so the dial never pairs "81" with "Pristine".
/// The same park and night seen again settles in 0.35 s with one light tick; later changes
/// (scrubbing nights, Tonight's dial stepped on) sweep on the shared spring, the night's track
/// cross-fading beneath, and dissolve under Reduce Motion. While the reveal is unseen and nobody can see it
/// (onboarding over the tabs, first light, another tab, the background), the dial waits empty.
/// The count-up runs at the display's rate, one value per frame from the time since it began, and
/// then stops; the ambient stars and the glint redraw at `Decoration.rate` at most. Crossing 70 and
/// 90, the orbiting stars quicken for a moment on the frame of the medium pulse; the landing's light
/// tick comes with one glow at the arc's tip, amber on the score's arc and starlight on the night's
/// track, where amber is the numeral's alone (a landing that is itself the step to 70 or 90 is
/// that milestone's pulse instead, never both). Under Reduce Motion the dial shows the answer still.
///
/// Only the drawing scales with the dial, the glass rim included (`DialMetrics`). The numeral is
/// part of the drawing; the band and "DARKNESS / 100" keep their own text styles and move below
/// the dial when the space offered is too small to hold them (onboarding, a small hero;
/// `labelsInside(offered:)`) or the text is at an accessibility size, where the numeral stays more
/// than twice the band's size, capped by the width. A later sweep moves the numeral with the arc
/// on one spring; the band word stands only beside a number of its own band, so the old word
/// steps away as the number leaves its band and the new one arrives as the number enters its own.
struct CelestialGauge: View {
    @Environment(\.skyResting) private var resting
    @Environment(\.nyx) private var palette
    @MotionReduced private var reduceMotion: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Landscape on iPhone (and iPhone Duo's outer display turned): a shorter dial, so the whole
    /// score sits in the window's height rather than under its bars.
    @Environment(\.verticalSizeClass) private var verticalSize
    private var reduceTransparency: Bool { access.reduceTransparency }
    @Environment(\.nyxAccess) private var access
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.nyxRevealHeld) private var revealHeld
    /// A page's cap on the dial at accessibility sizes (`gaugeAccessibleMax`); unbounded by default.
    @Environment(\.gaugeAccessibleMax) private var accessibleMax
    /// A page's height for the dial and its band word at accessibility sizes (`gaugeAccessibleHeight`).
    @Environment(\.gaugeAccessibleHeight) private var accessibleHeight
    @ScaledMetric(relativeTo:.title3) private var bandMetric=20.0
    /// The line height of the sunset and sunrise times under a small dial's ends, for the gap below them.
    @ScaledMetric(relativeTo:.caption2) private var timesLine=14.0
    let score: Int
    var hasForecast: Bool=true
    /// What the night's clouds rest on, spoken after the band: the caption's opening where a page reads the
    /// caption under the dial itself (`Night.noForecastSentence`), or the whole caption where none does. Nil keeps
    /// the general note ("Includes cloud forecast.", or for an early look "No full cloud forecast; usual clouds count.").
    var spokenBasis: String?=nil
    /// A still drawing for exported images (share cards): the score at once, no ambient motion,
    /// and no claim on the tilt sensor.
    var export=false
    /// The park, night and score this dial answers (`ScoreReveals.key`): the count-up plays once
    /// per key in a session and waits while it cannot be seen. Nil counts up on every first
    /// appearance, never waits, and remembers nothing.
    var revealKey: String?=nil
    /// The forecast models' range around the score (`modelRange`), drawn after the score settles.
    /// Nil draws none.
    var range: ClosedRange<Int>?=nil
    /// The milestone and landing ticks. Off for an example dial, so the real answer owns them.
    var haptics=true
    /// The night itself along the track (`NightRing`), with its park for the times at the ends and
    /// what VoiceOver says of it. Nil keeps the 0–100 track (a polar night or day).
    var night:(ring:NightRing,park:Park,spoken:String)?=nil
    /// Called with the `revealKey` the dial has settled on: after the landing, at once without
    /// motion, after each later sweep, and when a settled dial is handed a new key for the score it
    /// already shows. Tonight's subtle double tap waits for its own park and night to arrive here.
    var onSettled: ((String?)->Void)?=nil
    /// Where the arc has reached, 0…100.
    @State private var arc=0.0
    /// The numeral shown.
    @State private var shown=0
    /// Bumped once for each milestone (70, 90) a count-up crosses: the medium pulse.
    @State private var milestone=0
    @State private var landed=0
    /// When the count-up began, while it runs: the display's frames carry it from here (`tick`).
    @State private var countStart: Date?
    /// The key of the count-up under way, for its landing (`land`), whichever of the timer and the frames brings it.
    @State private var countKey: String?
    /// When each milestone was crossed, for the orbiting stars' brief quickenings (each adds its
    /// turn to the orbit for good, so a later one never winds an earlier one back).
    @State private var surges: [Date]=[]
    /// The landing, for the one amber glow at the arc's tip.
    @State private var glow: Date?
    /// The band word shows: the count has landed, was cut short, or never ran.
    @State private var settled=false
    /// The dial waits empty: before the first reveal, and while an unseen reveal is held.
    @State private var waiting=true
    /// The model range has faded in (after the word).
    @State private var rangeShown=false
    /// This dial has settled on a score once; any later score sweeps to it.
    @State private var revealedOnce=false
    /// The score whose count-up last started here: a different score arriving mid-count sweeps.
    @State private var countedScore: Int?
    /// Bumped by every reveal, so a cancelled one never writes over the one after it.
    @State private var generation=0
    /// Where an iPad's pointer rests over the dial: the glint on the glass follows it, like light on a real instrument.
    @State private var pointer: CGPoint?
    /// VoiceOver's sentence, built once per score and range rather than on every frame of the count.
    @State private var spoken=SpokenLabel()
    /// Whether any of the dial shows in its scroll view; the ambient stars rest while it is scrolled away.
    @State private var onScreen=true
    /// The dial's side, measured: it sizes the numeral, never where the labels go.
    @State private var side: CGFloat=300
    /// The space the page offers the whole instrument at standard text sizes.
    @State private var offered=CGSize(width:300,height:300)
    /// The words a sweep may keep while the number is still in their band (`sweepStart`): the word on
    /// show as it began and, while a scrub outruns the spring, the bands of the nights it passed.
    /// Empty when no word showed, so a word hidden before a sweep never comes back on the way.
    @State private var leavingBands: Set<ScoreBand>=[]
    /// A sweep is still travelling (its completion has not come), so the next one carries its bands.
    @State private var sweeping=false
    /// The numeral is the odometer's own count (with its rolling digits) rather than a sweep's.
    @State private var counting=false
    /// The width offered at accessibility sizes, where the dial grows with the text up to it.
    @State private var available: CGFloat=0
    /// The band word's height at accessibility sizes, for a dial held to a page's height (`accessibleSide(fitting:band:)`).
    @State private var bandHeight: CGFloat=0
    /// Band and units fit inside a dial this size at standard text sizes.
    nonisolated static let labelsInsideFrom: CGFloat=236
    /// Where the band and units go is decided by the space the page offers the instrument, never by
    /// the dial's own measured side: that side shrinks when the labels move below it, so a choice
    /// made from it would hold itself (a 240 pt hero stuck as a 183 pt ring with its word outside).
    /// No taller than on the widest iPhone (354 pt), as the dial itself. Where the dial is capped smaller
    /// (220 pt at compact height, where the labels still fit inside), the threshold is the cap: from 236 a
    /// park page in landscape put the labels below, grew past 236, put them back inside, and never settled.
    /// At compact height they go inside from `compactLabelsFrom`, lower than the cap, so a landscape dial a
    /// little short of height can keep its word beside the score (`TonightView.dialHeight`).
    nonisolated static func labelsInside(offered:CGSize,cap:CGFloat=354,from:CGFloat=labelsInsideFrom)->Bool { min(offered.width,offered.height,cap)>=min(from,cap) }
    /// The largest dial at compact height, and so the threshold there however large the text.
    nonisolated static let compactCap: CGFloat=220
    /// The smallest dial holding the band word and units inside at compact height: 190 pt at the default
    /// text size, where the longest words ("Excellente", "Dunkelheit / 100") clear the ticks and the rim's
    /// ends, and in step with the band word's size (`band`, the title 3 style's 20 pt scaled) above it.
    nonisolated static func compactLabelsFrom(band:Double)->CGFloat { (190*max(20,band)/20).rounded(.up) }
    private var labelsInside: Bool {
        guard !typeSize.isAccessibilitySize else { return false }
        return verticalSize == .compact ? Self.labelsInside(offered:offered,cap:Self.compactCap,from:Self.compactLabelsFrom(band:bandMetric)) : Self.labelsInside(offered:offered)
    }
    private var still: Bool { reduceMotion || export }
    /// An unseen reveal waits while nobody can watch it: onboarding or first light over the tabs,
    /// scrolled away or in another tab, or Nyx in the background. Not while merely inactive: a
    /// cold launch stays inactive for about a second with the dial already on screen.
    private var held: Bool { revealKey != nil && (revealHeld || !onScreen || scenePhase == .background) }
    private var bandVisible: Bool { still || settled }
    private var numeralVisible: Bool { still || !waiting }
    private var rangeVisible: Bool { still || (settled && rangeShown) }
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                let dial=min(Self.accessibleSide(band:bandMetric,width:available),accessibleMax,max(120,Self.accessibleSide(fitting:accessibleHeight,band:bandHeight)))
                VStack(spacing:16) {
                    ZStack { bezel; drawing; numeral(size:Self.accessibleNumeral(band:bandMetric,side:dial)) }.frame(width:dial,height:dial)
                        .preference(key:GaugeRingSideKey.self,value:dial)
                    // The ring is open at the bottom: the word sits 16 pt under its rounded ends, not under the square's empty corner.
                    band.onGeometryChange(for:CGFloat.self) { $0.size.height.rounded(.up) } action:{ bandHeight=$0 }
                        .padding(.top,Self.accessibleBandGap(side:dial))
                    units
                }
                .frame(maxWidth:.infinity)
                .onGeometryChange(for:CGFloat.self) { $0.size.width } action:{ available=$0 }
            } else {
                VStack(spacing:6) {
                    ZStack { bezel; drawing }
                        .overlay { VStack(spacing:5) { numeral(size:side*0.36); if labelsInside { band; units.padding(.top,side<270 ? 2 : 8) } } }
                        // Square first, then capped: capped first, a page that proposes no height (the park's)
                        // got a 300 × 354 frame with 27 pt of empty sky above the dial and below it.
                        .aspectRatio(1,contentMode:.fit).frame(maxWidth:verticalSize == .compact ? Self.compactCap : 300)
                        .onGeometryChange(for:CGFloat.self) { min($0.size.width,$0.size.height) } action:{ side=$0 }
                        // No taller than on the widest iPhone, so a wide column does not open a gap around the dial.
                        .frame(maxWidth:354)
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location): pointer=location
                            case .ended: pointer=nil
                            }
                        }
                    // Below a small dial, a clear 8 pt under the sunset and sunrise times hung from its open ends
                    // (in whole points, so the few passes as the dial shrinks to make room settle).
                    if !labelsInside { band.padding(.top,night == nil ? 0 : max(10,(NightRingEnds.top(side:side)+timesLine-side/2+8).rounded(.up))); units }
                }
                // The whole space offered decides the labels' place (`labelsInside(offered:)`). A page
                // that proposes no height (the park page) offers the instrument's own height.
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .onGeometryChange(for:CGSize.self) { CGSize(width:$0.size.width.rounded(.down),height:$0.size.height.rounded(.down)) } action:{ offered=$0 }
            }
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityInputLabels([Text("Score"),Text("Darkness score")])
        .task(id:RevealTrigger(score:score,held:held)) { await reveal() }
        .onDisappear { if !revealedOnce { countedScore=nil } }
        // A dial coming back into view, or Nyx coming back to the front, never finds a bare numeral.
        .onAppear { settleIfStranded() }
        .onChange(of:scenePhase) { _,phase in if phase == .active { settleIfStranded() } }
        // Another park or night with the score already on the dial: nothing moves, but it has settled.
        .onChange(of:revealKey) { _,key in if settled && !waiting && shown==score { onSettled?(key) } }
        // The count's frames: one value per display frame, read from the time since it began, and
        // no frames at all once no count runs (landed, cut short, overtaken or held).
        // One display link per count, keyed by its start: a score that changes mid-count (a forecast
        // settling) leaves it running, and the next count gets a fresh one.
        .background { if Self.framesRun(countStart:countStart,counting:counting,still:still), let countStart { CountFrames(start:countStart) { tick($0) }.equatable().id(countStart) } }
        .sensoryFeedback(.impact(weight:.medium),trigger:milestone) { _,_ in haptics }
        .sensoryFeedback(.impact(weight:.light),trigger:landed) { _,_ in haptics }
        .onScrollVisibilityChange(threshold:0.02) { onScreen=$0 }
        // Tilt only while the glint can be drawn and the dial is in view.
        .motionTilt(onScreen && !export && !reduceMotion && !palette.nightVision && !access.reduceHighlighting && !access.reducedResources,fast:true)
    }
    /// The label is the settled answer from the first frame (VoiceOver never hears the count),
    /// with the models' range when the dial draws it.
    private var accessibilityText: String {
        spoken.text(for:SpokenLabel.Inputs(score:score,hasForecast:hasForecast,basis:spokenBasis,range:range)) { inputs in
            let basis=inputs.basis ?? (inputs.hasForecast ? String(localized:"Includes cloud forecast.") : String(localized:"No full cloud forecast; usual clouds count."))
            let label=String(localized:"Darkness score \(inputs.score) out of 100. \(ScoreBand.band(inputs.score).label). \(basis)")
            guard let range=inputs.range else { return label }
            return label+" "+String(localized:"Score range across forecast models: \(range.lowerBound) to \(range.upperBound).")
        }+(night.map { " "+$0.spoken } ?? "")
    }
    // MARK: The count-up

    /// The odometer's progress `t` seconds in: a critically damped settle, so the count gathers
    /// itself for its first tenths (fastest about `settle` in) instead of leaving rest at full speed,
    /// then lands as softly as before. The shape of a spring released from rest, as the rings fill.
    nonisolated static func progress(_ t:Double,settle:Double=countSettle)->Double { t<=0 ? 0 : 1-(1+t/settle)*exp(-t/settle) }
    nonisolated static let countSettle=0.2
    /// The arc leads the numeral by this much.
    nonisolated static let numeralLag=0.08
    /// The numeral `t` seconds into the count-up.
    nonisolated static func countValue(score:Int,at t:Double)->Int { min(score,Int((Double(score)*progress(t-numeralLag)).rounded())) }
    /// The numeral a frame of the count may show: never the score itself, which only the landing
    /// writes, so a score of 70 or 90 gets its milestone from the landing alone (one haptic, never two).
    nonisolated static func frameValue(score:Int,at t:Double)->Int { min(countValue(score:score,at:t),max(0,score-1)) }
    /// The milestones a step of the count from `old` to `new` crosses (70 and 90), for the medium ticks.
    nonisolated static func milestones(from old:Int,to new:Int)->[Int] { [70,90].filter { old<$0 && new>=$0 } }
    /// The display's frames drive the dial only while a count-up runs: started, not yet landed, cut
    /// short or overtaken, and not drawn still.
    nonisolated static func framesRun(countStart:Date?,counting:Bool,still:Bool)->Bool { countStart != nil && counting && !still }
    /// Whether a reveal leaves a count running: only the odometer starts one; every other plan
    /// stops whatever count an earlier reveal left behind.
    nonisolated static func counts(after plan:RevealPlan)->Bool { plan == .odometer }
    /// The one haptic a landing plays: the medium pulse when the landing's own step reaches 70 or
    /// 90 (a score of exactly 70 or 90 whose last frame stopped short of it), else the light tick.
    /// Never both at once.
    nonisolated enum LandingPulse: Equatable, Sendable { case light, milestone }
    nonisolated static func landingPulse(from shown:Int,score:Int)->LandingPulse { milestones(from:shown,to:score).isEmpty ? .light : .milestone }
    /// How long the count-up runs for a score: until the numeral rounds to it.
    nonisolated static func duration(score:Int)->Double {
        guard score>0 else { return 0 }
        // Where (1+x)e^-x falls to 1/(2.2 score), a little past the numeral's last half step: the
        // fixed point of x = ln(2.2 score (1+x)), which settles to the frame within a few turns.
        let k=2.2*Double(score)
        var x=log(k)
        for _ in 0..<8 { x=log(k*(1+x)) }
        return countSettle*x+numeralLag
    }
    /// How far (radians) a milestone's quickening has carried the orbiting stars `t` seconds after it:
    /// a brief extra turn of about 20° that is fastest at once and settled within about a second.
    /// It is the integral of a decaying speed, so the stars speed up and slow down without jumping.
    nonisolated static let surgeAngle=0.35, surgeSettle=0.3
    nonisolated static func surgeTurn(_ t:Double)->Double { t<=0 ? 0 : surgeAngle*(1-exp(-t/surgeSettle)) }
    /// How fully an orbiting star at angle `a` (radians) shows beside the dial's opening (40°…140°, under
    /// its ends): 0 inside it, 1 from 12° outside it, so a star fades rather than blinks out.
    nonisolated static func openingClearance(_ a:Double)->Double {
        let turn=(a*180/Double.pi).truncatingRemainder(dividingBy:360), degrees=turn<0 ? turn+360 : turn
        return min(1,max(0,(abs(degrees-90)-50)/12))
    }
    /// The landing's amber glow `t` seconds in: how strong and how far it has spread, both 0 to 1.
    nonisolated static func landingGlow(_ t:Double)->(strength:Double,spread:Double) {
        guard t>=0, t<1.2 else { return (0,t<0 ? 0 : 1) }
        return (exp(-t/0.35)*min(1,t/0.04),1-exp(-t/0.25))
    }
    /// How long a score already seen this session takes to settle.
    nonisolated static let settleDuration=NyxMotion.settleDuration

    /// What a reveal does, decided before anything moves:
    /// - `instant`: Reduce Motion and exported images show the score at once, even while held.
    /// - `sweep`: this dial already settled once, or its count was overtaken by a new score (cached,
    ///   then computed): the shared spring to the new score, a light tick only if it never landed.
    /// - `settle`: the park, night and score were revealed earlier this session: a 0.35 s spring,
    ///   one light tick, no milestone pulses.
    /// - `hold`: unseen, and nobody can watch: the dial waits empty and silent.
    /// - `odometer`: the full count-up, the only reveal that marks its key as seen.
    nonisolated enum RevealPlan: Equatable, Sendable { case hold, instant, sweep, settle, odometer }
    nonisolated static func plan(seen:Bool,held:Bool,reduceMotion:Bool,export:Bool,alreadyRevealed:Bool)->RevealPlan {
        if reduceMotion || export { return .instant }
        if alreadyRevealed { return .sweep }
        if seen { return .settle }
        if held { return .hold }
        return .odometer
    }
    /// Whether a reveal finds this dial already answered: it settled once, or its count-up for a
    /// different score was under way when the new score arrived.
    nonisolated static func alreadyRevealed(revealedOnce:Bool,countedScore:Int?,score:Int)->Bool {
        revealedOnce || countedScore.map { $0 != score } == true
    }
    /// The part of the dial a reveal decides: where the arc is, the numeral, and whether the word shows.
    nonisolated struct Face: Equatable, Sendable {
        var arc: Double
        var shown: Int
        var settled: Bool
        static let empty=Face(arc:0,shown:0,settled:false)
        static func answer(_ score:Int)->Face { Face(arc:Double(score),shown:score,settled:true) }
    }
    /// How long past its end a count may wait for its own timer before a frame or an appearance lands it
    /// (`resting`): the timer normally lands it on time, so this never changes a normal count.
    nonisolated static let landingGrace=0.25
    /// The dial as it may stand, whatever path led here: a numeral without its word only while a count-up
    /// is carrying it (`elapsed`, seconds since it began, within its duration and `landingGrace`). An empty,
    /// waiting dial and a settled one stand as they are; any other face that shows a numeral is the whole
    /// answer. It catches a count whose landing never came on time (its timer late behind a busy launch,
    /// as a restored iPad window can be) and a count whose frames stopped with no reveal after it.
    nonisolated static func resting(_ face:Face,score:Int,waiting:Bool,elapsed:Double?)->Face {
        if waiting || face.settled { return face }
        if let elapsed, elapsed<duration(score:score)+landingGrace { return face }
        return .answer(score)
    }
    /// Where each plan leaves the dial: the whole answer, or empty while held. The odometer starts empty.
    nonisolated static func face(after plan:RevealPlan,score:Int)->Face {
        switch plan {
        case .hold, .odometer: .empty
        case .instant, .sweep, .settle: .answer(score)
        }
    }
    /// What a cancelled count-up leaves behind. SwiftUI cancels the old task when the score or the
    /// hold changes and starts the next reveal at once, so the old count's cleanup can run before or
    /// after the new reveal has written the dial. If no reveal came after it (`generation == mine`,
    /// the dial left the screen), it ends on the whole answer, so the word is never left hidden
    /// beside a number. If one did, it leaves that reveal's dial alone, never writing an old score.
    nonisolated static func cancelled(_ face:Face,score:Int,generation:Int,mine:Int)->Face {
        generation==mine ? .answer(score) : face
    }
    private var face: Face {
        get { Face(arc:arc,shown:shown,settled:settled) }
        nonmutating set { arc=newValue.arc; shown=newValue.shown; settled=newValue.settled }
    }
    private func reveal() async {
        generation+=1
        // A count this reveal overtakes stops here, whatever its own cleanup does later: its frames end
        // with it, and only the odometer below starts the next.
        countStart=nil
        let mine=generation, key=revealKey
        let plan=Self.plan(seen:key.map { ScoreReveals.seen.contains($0) } ?? false,held:held,reduceMotion:reduceMotion,export:export,
                           alreadyRevealed:Self.alreadyRevealed(revealedOnce:revealedOnce,countedScore:countedScore,score:score))
        if !Self.counts(after:plan) { counting=false }
        let end=Self.face(after:plan,score:score)
        switch plan {
        case .instant:
            face=end; waiting=false; rangeShown=true; counting=false; leavingBands=[]; sweeping=false
            onSettled?(key)
        case .hold:
            face=end; waiting=true; rangeShown=false; countedScore=nil; leavingBands=[]; sweeping=false; counting=false
        case .sweep, .settle:
            // The numeral and the arc travel on one spring (`DialNumeral`, `DialFace`), and the word
            // reads the same travelling number (`DialBandWord`, `wordShown`): the old word only while
            // the number stays in its band, the new one as soon as the number is in its own.
            let landing = plan == .settle || !revealedOnce
            let start=Self.sweepStart(from:face,to:score,carrying:sweeping ? leavingBands : [])
            let rangeWaits = !rangeShown
            counting=false; leavingBands=start.leaving; sweeping=true
            withAnimation(plan == .settle ? NyxMotion.settle : NyxMotion.spring,completionCriteria:.logicallyComplete) {
                face=start.face; waiting=false
            } completion: {
                // A later reveal owns the dial now: its own landing ticks and brings the range.
                guard generation==mine else { return }
                sweeping=false
                if landing { landed+=1 }
                // A range not yet shown (a count overtaken) still comes last: the word arrived as the
                // number entered its band, and the spring's completion is already a beat after that.
                if rangeWaits { withAnimation(NyxMotion.spring) { rangeShown=true } }
            }
            revealedOnce=true
            if plan == .sweep { ScoreReveals.note(key,plan:.sweep,landed:true) }
            onSettled?(key)
        case .odometer:
            await count(key:key,generation:mine)
        }
    }
    /// How a sweep or a settle begins from the dial as it stands: it heads for the whole answer
    /// (the word's slot shown, so the word can arrive as the number does), and the word on show,
    /// if any, may stay only while the number remains in its band. A word not showing (a count
    /// overtaken before it landed, a dial still empty) leaves nothing behind, so the bands a
    /// single sweep passes never flash their words. `carrying` is the previous sweep's bands while
    /// it is still travelling: a scrub outruns the spring, so the number can still be in the band
    /// of a night two detents back, and that night's word may stay beside it.
    nonisolated struct SweepStart: Equatable, Sendable { var face: Face; var leaving: Set<ScoreBand> }
    nonisolated static func sweepStart(from current:Face,to score:Int,carrying:Set<ScoreBand>=[])->SweepStart {
        SweepStart(face:.answer(score),leaving:current.settled ? carrying.union([ScoreBand.band(current.shown)]) : carrying)
    }
    /// The word beside the travelling numeral: its band's word when that is the target's band or a
    /// band the sweep may keep, otherwise none. Never a word from another band than the number's.
    nonisolated static func wordShown(numeral:Int,leaving:Set<ScoreBand>,target:ScoreBand)->ScoreBand? {
        let band=ScoreBand.band(numeral)
        return band == target || leaving.contains(band) ? band : nil
    }
    /// The whole number a sweeping numeral shows for `value` on its way to `target`: rounded, held
    /// to 0…100, and within 1.2 points of the target the target itself, so the spring's small
    /// overshoot never flickers a digit past the answer and back.
    nonisolated static func numeral(value:Double,target:Int)->Int {
        if abs(value-Double(target))<1.2 { return target }
        return min(100,max(0,Int(value.rounded())))
    }
    private func count(key:String?,generation mine:Int) async {
        countedScore=score
        face=Self.face(after:.odometer,score:score); waiting=false; rangeShown=false; counting=true; leavingBands=[]; sweeping=false
        let interval=LaunchSignposts.begin("Score reveal"), began=Date.now
        var finished=false
        defer {
            if !finished {
                LaunchSignposts.end(interval)
                ScoreReveals.note(key,plan:.odometer,landed:false)
                // Cut short: the whole answer if nothing followed, otherwise the next reveal's dial.
                face=Self.cancelled(face,score:score,generation:generation,mine:mine)
                if generation==mine { counting=false; countStart=nil }
            }
        }
        // The display's frames carry the count from here (`tick`); this task only waits for its end.
        countStart=began; countKey=key
        try? await Task.sleep(for:.seconds(Self.duration(score:score)))
        guard !Task.isCancelled else { return }
        finished=true
        LaunchSignposts.end(interval); LaunchSignposts.firstLanding(countStarted:began)
        land(generation:mine)
    }
    /// The count's landing, once: the task's timer brings it at the count's end, or, when that timer is
    /// late, the first frame or appearance past the end (`settleIfStranded`). Whichever comes second finds
    /// the count already landed and does nothing.
    private func land(generation mine:Int) {
        guard generation==mine, countStart != nil else { return }
        countStart=nil
        let key=countKey
        // The final digit, the word, one haptic and the tip's amber glow in one transaction. A landing
        // that itself reaches 70 or 90 is that milestone's pulse (with its quickening), not a second tick.
        let pulse=Self.landingPulse(from:shown,score:score)
        withAnimation(NyxMotion.spring,completionCriteria:.logicallyComplete) {
            face = .answer(score); glow = .now
            switch pulse {
            case .light: landed+=1
            case .milestone: milestone+=1; surges.append(.now)
            }
        } completion: {
            // At rest the numeral is the sweep's, so a later score travels with the arc.
            if generation==mine { counting=false }
        }
        revealedOnce=true
        ScoreReveals.note(key,plan:.odometer,landed:true)
        onSettled?(key); showRange()
    }
    /// Holds the dial to `resting`: a count past its end lands now, and a numeral left without its word
    /// by any other path becomes the whole answer at once. Does nothing to a normal reveal.
    private func settleIfStranded() {
        let running=counting ? countStart : nil
        let elapsed=running.map { Date.now.timeIntervalSince($0) }
        let rest=Self.resting(face,score:score,waiting:waiting,elapsed:elapsed)
        guard rest != face else { return }
        if running != nil { land(generation:generation); return }
        face=rest; counting=false; revealedOnce=true
        onSettled?(revealKey); showRange()
    }
    /// One frame of the count-up: the arc and the numeral where they are `now` seconds in.
    /// A milestone is felt and seen on the frame that reaches it: the medium pulse and the stars
    /// quickening. Only here, so a held, landed or overtaken dial never pulses.
    private func tick(_ now:Date) {
        guard counting, let countStart else { return }
        let t=now.timeIntervalSince(countStart)
        // Past the count's end with its timer late: this frame lands it.
        if t>=Self.duration(score:score)+Self.landingGrace { settleIfStranded(); return }
        let value=Self.frameValue(score:score,at:t)
        if !Self.milestones(from:shown,to:value).isEmpty { milestone+=1; surges.append(now) }
        arc=Double(score)*Self.progress(t)
        shown=value
    }
    /// Uncertainty comes last: the model range fades in a beat after the word.
    private func showRange() {
        withAnimation(NyxMotion.spring.delay(0.3)) { rangeShown=true }
    }
    /// The forecast models' range to draw around a score (`NightOutlook.scoreRange`, which already
    /// holds the score), by the rule the watch's night view shares (`NightOutlook.dialRange`).
    nonisolated static func modelRange(_ outlook:NightOutlook?,basis:CloudBasis)->ClosedRange<Int>? {
        outlook?.dialRange(basis:basis)
    }
    // MARK: Parts

    /// The number the dial shows, as a value the shared spring can carry: a sweep moves it with the
    /// arc in the same transaction.
    private var numeralValue: Double { Double(still ? score : shown) }
    private func numeral(size:CGFloat)->some View {
        DialNumeral(value:numeralValue,target:still ? score : shown,rolling:counting && !still,size:max(24,size),color:palette.accent)
            .opacity(numeralVisible ? 1 : 0)
            // Drawn still, a new score (Tonight's dial stepped to another night) dissolves in rather than
            // sweeping or cutting: one numeral per score, faded by the page's own transaction (`NyxMotion.fade`).
            .id(still ? score : -1).transition(.opacity)
    }
    /// At accessibility sizes the numeral is at least 2.2 times the band label's size (and never
    /// under the standard 108 pt), the dial drawn around it, never wider than the column.
    nonisolated static func accessibleNumeral(band:Double,side:Double)->Double { min(max(108,band*2.2),side*0.42) }
    nonisolated static func accessibleSide(band:Double,width:Double)->Double {
        let wanted=max(108,band*2.2)/0.36
        return max(160,min(width>0 ? width : 300,wanted))
    }
    /// From the dial's square to its band word at accessibility sizes: up into the ring's open bottom,
    /// 16 pt under its rounded ends (with the stack's 16 pt spacing).
    nonisolated static func accessibleBandGap(side:Double)->Double { NightRingEnds.top(side:side)-8-side/2 }
    /// The largest dial at accessibility sizes that stands, with its band word (`band` points tall)
    /// under it, within `height` (an iPhone in landscape, where the score must clear the tab bar);
    /// unbounded for a page that sets no height.
    nonisolated static func accessibleSide(fitting height:Double,band:Double)->Double {
        guard height.isFinite else { return .infinity }
        let whole={ (side:Double) in side+16+accessibleBandGap(side:side)+band }
        var low=0.0, high=max(0,height)
        for _ in 0..<24 { let mid=(low+high)/2; if whole(mid)<=height { low=mid } else { high=mid } }
        return low.rounded(.down)
    }
    /// Always laid out, so its slot is reserved and nothing moves when it arrives (at accessibility
    /// sizes too). It shows once the count has landed; a sweep keeps the old word only while the
    /// number stays in its band, and the new word fades in as the number enters its own. It never
    /// steps through the bands the number passes.
    private var band:some View {
        DialBandWord(value:numeralValue,target:still ? score : shown,leaving:still ? [] : leavingBands,color:palette.ink,still:still)
            .opacity(bandVisible ? 1 : 0).blur(radius:bandVisible ? 0 : 6)
            // Drawn still, the word dissolves with its numeral (`numeral(size:)`).
            .id(still ? score : -1).transition(.opacity)
    }
    /// The scale, in sentence case (the page's one row of capitals is its facts line). Left out at
    /// accessibility sizes, where it grew larger than the band; the gauge's spoken label says "out of 100".
    @ViewBuilder private var units:some View {
        if !typeSize.isAccessibilitySize { Text("Darkness / 100").font(.caption2).foregroundStyle(palette.muted).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true) }
    }
    /// The instrument's body: a ring of Liquid Glass the arc runs along, so the dial reads as an
    /// object, not a chart. Solid and dark under Reduce Transparency and in night vision, where
    /// glass would flatten toward the text colour.
    @ViewBuilder private var bezel:some View {
        if reduceTransparency || palette.nightVision || palette.highContrast {
            DialRing().fill(palette.panel.opacity(0.9)).overlay(DialRing().stroke(palette.line,lineWidth:0.5*palette.stroke))
        } else {
            Color.clear.glassEffect(.clear,in:DialRing())
        }
    }
    private var drawing:some View {
        let displayed=reduceMotion || export ? Double(score) : arc
        return ZStack {
            if let night {
                // The track is the night, drawn from sunset as the score counts up; the score is the numeral's.
                // Another night (Tonight's dial stepped on) cross-fades in a quarter second, whatever moves the
                // page: a scrub outruns the shared spring, and longer fades would stack blurred tracks.
                ZStack {
                    NightTrack(reveal:score>0 ? min(1,displayed/Double(score)) : 1,ring:night.ring,palette:palette,glow:access.glow)
                    if !typeSize.isAccessibilitySize { NightRingEnds(ring:night.ring,park:night.park).opacity(numeralVisible ? 1 : 0) }
                }
                .id(NightFace(park:night.park.id,sunset:night.ring.sunset)).transition(.opacity.animation(NyxMotion.fade))
            } else {
                // The models' range sits under the arc; a hairline outside it where glows are dimmed or red.
                if let range {
                    ModelRangeBand(range:range,score:displayed,palette:palette,glow:access.glow,hairline:palette.highContrast || palette.nightVision || access.reduceHighlighting)
                        .opacity(rangeVisible ? 1 : 0)
                }
                DialFace(value:displayed,hasForecast:hasForecast,palette:palette,glow:access.glow)
            }
            ambient(displayed)
        }.accessibilityHidden(true)
    }
    /// The glint, the leading star's pulse and the orbiting stars: decoration that travels, at the
    /// display's rate (`Decoration.movingInterval`), still under Reduce Motion, reduced resources and in exported images, and resting by the
    /// one rule (`Decoration.rests`): covered, scrolled out of view, Low Power Mode, a hot device.
    private func ambient(_ displayed:Double)->some View {
        let still=reduceMotion || export || access.reducedResources
        let rests=Decoration.rests(still:still,covered:resting,offscreen:!onScreen || scenePhase == .background)
        let surges=self.surges, glow=self.glow
        return TimelineView(.animation(minimumInterval:Decoration.movingInterval,paused:rests)) { timeline in
            Canvas { context,size in
                let dial=min(size.width,size.height), k=DialMetrics.scale(side:dial)
                let center=CGPoint(x:size.width/2,y:size.height/2), radius=dial/2-DialMetrics.inset(side:dial)
                let t=still ? 0 : Decoration.time(timeline.date)
                // The leading star: on the night's track, where the night has got to. Without a night to draw (polar night, midnight Sun) there is no star: it would mark the score on the ring.
                let lead:Double?=night?.ring.now
                let tip=Angle.degrees(140+260*(lead ?? 0))
                // Specular glint on the glass rim. It slides with the phone's tilt, as light on a real dial would.
                if !reduceMotion && !export && !palette.nightVision && !access.reduceHighlighting && !access.reducedResources {
                    let tilt=MotionTilt.shared
                    let mid=pointer.map { atan2($0.y-center.y,$0.x-center.x) } ?? (-90+tilt.x*55-tilt.y*12)*Double.pi/180, half=22*Double.pi/180
                    var glint=Path(); glint.addArc(center:center,radius:radius+11*k,startAngle:.radians(mid-half),endAngle:.radians(mid+half),clockwise:false)
                    let from=CGPoint(x:center.x+cos(mid-half)*radius,y:center.y+sin(mid-half)*radius), to=CGPoint(x:center.x+cos(mid+half)*radius,y:center.y+sin(mid+half)*radius)
                    context.stroke(glint,with:.linearGradient(Gradient(colors:[.white.opacity(0),.white.opacity(0.35),.white.opacity(0)]),startPoint:from,endPoint:to),style:StrokeStyle(lineWidth:2.5,lineCap:.round))
                }
                if lead != nil {
                    let point=CGPoint(x:center.x+cos(tip.radians)*radius,y:center.y+sin(tip.radians)*radius)
                    let pulse=still ? 1 : 0.85+0.15*sin(t*2.4)
                    // The star is "now", a time, not the score: starlight, as the track is.
                    let light=palette.ink
                    context.fill(Path(ellipseIn:CGRect(x:point.x-10,y:point.y-10,width:20,height:20)),with:.radialGradient(Gradient(colors:[light.opacity(0.6*pulse*access.glow),light.opacity(0)]),center:point,startRadius:0,endRadius:10))
                    // The landing: one bloom at the tip, gone in about a second. Only while the
                    // stars are moving, so a resting dial never holds it on screen.
                    let age=glow.map { timeline.date.timeIntervalSince($0) } ?? -1
                    if !rests, !access.reduceHighlighting, age>=0, age<1.2 {
                        let bloom=Self.landingGlow(age), r=10+14*bloom.spread
                        context.fill(Path(ellipseIn:CGRect(x:point.x-r,y:point.y-r,width:2*r,height:2*r)),with:.radialGradient(Gradient(colors:[light.opacity(0.55*bloom.strength*access.glow),light.opacity(0)]),center:point,startRadius:0,endRadius:r))
                    }
                    context.fill(Path(ellipseIn:CGRect(x:point.x-3.2,y:point.y-3.2,width:6.4,height:6.4)),with:.color(palette.ink))
                }
                // Orbiting stars: a loose ring that swirls faster and twinkles harder as the score rises,
                // and quickens for a moment as the count crosses 70 and 90 (`surgeTurn`).
                let energy=pow(Double(score)/100,3)
                let extra=surges.reduce(0) { $0+Self.surgeTurn(timeline.date.timeIntervalSince($1)) }
                for i in 0..<28 {
                    let seed=Double(i)*12.9898
                    let jitter=sin(seed)*43758.5453; let unit=jitter-floor(jitter)
                    let speed=(0.02+0.22*energy)*(i%2==0 ? 1 : 0.72)
                    let a=Double(i)*2*Double.pi/28+unit*0.4+t*speed+extra*(i%2==0 ? 1 : 0.72)
                    let orbit=radius+(9+unit*9)*k
                    let twinkle=still ? 0.8 : 0.55+0.45*sin(t*(1.2+2.6*energy)+seed)
                    let big=i%4==0
                    let d=big ? 2.6 : 1.4+unit
                    // Under a night the opening holds the sunset and sunrise times: stars fade out on the way in, never crossing the digits.
                    let clear=night == nil || typeSize.isAccessibilitySize ? 1 : Self.openingClearance(a)
                    if clear<=0 { continue }
                    context.fill(Path(ellipseIn:CGRect(x:center.x+cos(a)*orbit-d/2,y:center.y+sin(a)*orbit-d/2,width:d,height:d)),with:.color(palette.ink.opacity((big ? 0.75 : 0.4)*twinkle*clear)))
                }
            }
        }
    }
}
/// The side of a dial's ring at accessibility sizes, 0 at other sizes: for a page that sets controls either
/// side of it (Tonight's steps on an iPhone in landscape).
struct GaugeRingSideKey:PreferenceKey {
    static let defaultValue=0.0
    static func reduce(value:inout Double,nextValue:()->Double) { value=max(value,nextValue()) }
}
/// The dial's numeral. Animatable, so a sweep carries the number on the same spring as the arc
/// (`DialFace`) and number and needle travel together; the odometer writes its own count and keeps
/// its rolling digits (`rolling`).
private struct DialNumeral: View, Animatable {
    var value: Double
    let target: Int
    let rolling: Bool
    let size: CGFloat
    let color: Color
    var animatableData: Double { get { value } set { value=newValue } }
    var body: some View {
        Text(CelestialGauge.numeral(value:value,target:target),format:.number)
            .scoreNumeral(size:size,accent:color).contentTransition(rolling ? .numericText(value:value) : .identity)
            .lineLimit(1).fixedSize()
    }
}
/// The band word, which reads the same travelling number as the numeral: it never stands beside a
/// number from another band (`CelestialGauge.wordShown`).
private struct DialBandWord: View, Animatable {
    var value: Double
    let target: Int
    let leaving: Set<ScoreBand>
    let color: Color
    let still: Bool
    var animatableData: Double { get { value } set { value=newValue } }
    var body: some View {
        let targetBand=ScoreBand.band(target)
        let word=CelestialGauge.wordShown(numeral:CelestialGauge.numeral(value:value,target:target),leaving:leaving,target:targetBand)
        // A word steps away at once as the number leaves its band, and the next fades in on the
        // settle's short spring as the number enters its own; between two kept words it changes in
        // place. A cross-fade would ghost the old word beside the new number.
        Text((word ?? targetBand).label).bandWord(.title3,ink:color).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            .contentTransition(.identity)
            // Only the fade animates: a word changing in place must not slide as its width changes.
            .transaction { $0.animation=nil }
            .opacity(word == nil ? 0 : 1)
            .animation(word == nil || still ? nil : NyxMotion.settle,value:word)
    }
}
/// The dial's well, track and ticks where there is no night to draw (no sunset or no sunrise: a polar
/// night, the midnight Sun): never a fill, so the ring never reads as the score, which is the numeral's
/// alone, as on every other night. `value` stays for the models' range band, which rides beside it.
private struct DialFace: View, Animatable {
    var value: Double
    let hasForecast: Bool
    let palette: NyxPalette
    let glow: Double
    var animatableData: Double { get { value } set { value=newValue } }
    var body: some View {
        Canvas { context,size in
            let dial=min(size.width,size.height), k=DialMetrics.scale(side:dial)
            let center=CGPoint(x:size.width/2,y:size.height/2), radius=dial/2-DialMetrics.inset(side:dial)
            // A soft inner shadow: the numeral sits inside the instrument, not on top of the sky.
            // Its rim fades to nothing, so no disc edge shows through the dial's open bottom on a twilight sky.
            let well=radius-14*k
            context.fill(Path(ellipseIn:CGRect(x:center.x-well,y:center.y-well,width:2*well,height:2*well)),with:.radialGradient(Gradient(stops:[.init(color:.black.opacity(0.55),location:0),.init(color:.black.opacity(0.35),location:0.8),.init(color:.clear,location:1)]),center:center,startRadius:0,endRadius:well))
            let start=Angle.degrees(140), end=Angle.degrees(400)
            var track=Path(); track.addArc(center:center,radius:radius,startAngle:start,endAngle:end,clockwise:false)
            context.stroke(track,with:.color(palette.line),style:StrokeStyle(lineWidth:1.2*palette.stroke,lineCap:.round))
            for tick in 0..<41 {
                let a=(140+Double(tick)*6.5)*Double.pi/180
                let outer=radius-8*k, inner=radius-(tick%10==0 ? 17 : 12)*k
                let aPoint=CGPoint(x:center.x+cos(a)*outer,y:center.y+sin(a)*outer)
                let bPoint=CGPoint(x:center.x+cos(a)*inner,y:center.y+sin(a)*inner)
                var line=Path(); line.move(to:aPoint); line.addLine(to:bPoint)
                context.stroke(line,with:.color(tick%10==0 ? palette.ink.opacity(0.35) : palette.line),lineWidth:(tick%10==0 ? 0.9 : 0.6)*palette.stroke)
            }
        }
    }
}
/// The forecast models' range along the track, from the score the cloudiest model would give to
/// the clearest's: a soft amber glow riding the rim beside the arc, in the language of the time
/// river's model glow. Under Increase Contrast, night vision and Reduce Highlighting it is a 1.5 pt hairline
/// just outside the track with a small tick at each end, so it never reads as more arc. No
/// dashes: on this dial dashes mean "no full forecast". Near either end of the dial the span and
/// its ticks are held on the track, and a tick never sits under the leading star (`tickAngles`).
struct ModelRangeBand: View {
    let range: ClosedRange<Int>
    /// Where the leading star is (the score as drawn).
    let score: Double
    let palette: NyxPalette
    let glow: Double
    let hairline: Bool
    /// The dial's angle for a score: 140° at 0, 400° at 100.
    nonisolated static func angle(_ score:Double)->Double { 140+260*score/100 }
    /// The span's ends in degrees, held inside the track by `cap` degrees (a round cap's reach), so
    /// a range ending at 0 or 100 never runs past the end of the dial.
    nonisolated static func spanAngles(_ range:ClosedRange<Int>,cap:Double)->(from:Double,to:Double) {
        let low=angle(0)+cap, high=angle(100)-cap
        let from=min(max(angle(Double(range.lowerBound)),low),high), to=min(max(angle(Double(range.upperBound)),low),high)
        return (from,max(from,to))
    }
    /// The end ticks in degrees. Each is held on the track (`cap` degrees inside either end), and one
    /// that would fall within `clearance` degrees of the leading star moves outward, away from the
    /// span, just clear of it (by at most the clearance, about a point and a half of score on
    /// Tonight's dial). Where the track has no room left beyond the star, the star is at that end
    /// of the range and stands for it, and that tick is left out.
    nonisolated static func tickAngles(_ range:ClosedRange<Int>,score:Double,cap:Double,clearance:Double)->[Double] {
        let low=angle(0)+cap, high=angle(100)-cap, tip=angle(min(max(score,0),100))
        var ticks:[Double]=[]
        for (value,outward) in [(range.lowerBound,-1.0),(range.upperBound,1.0)] {
            var tick=min(max(angle(Double(value)),low),high)
            if abs(tick-tip)<clearance { tick=tip+outward*clearance }
            if tick>=low-0.0001 && tick<=high+0.0001 { ticks.append(tick) }
        }
        return ticks
    }
    var body: some View {
        Canvas { context,size in
            let dial=min(size.width,size.height), k=DialMetrics.scale(side:dial)
            let center=CGPoint(x:size.width/2,y:size.height/2), radius=dial/2-DialMetrics.inset(side:dial)
            let degrees=180/Double.pi
            // A tick is a short line with a round cap; the star is 3.2 pt with a 10 pt glow.
            let tickCap=(1.2*palette.stroke)/2/radius*degrees, clearance=8/radius*degrees
            let ticks=Self.tickAngles(range,score:score,cap:tickCap,clearance:clearance).map { Angle.degrees($0) }
            if hairline {
                let r=radius+7*k
                let span=Self.spanAngles(range,cap:0)
                var path=Path(); path.addArc(center:center,radius:r,startAngle:.degrees(span.from),endAngle:.degrees(span.to),clockwise:false)
                for end in ticks {
                    path.move(to:CGPoint(x:center.x+cos(end.radians)*(r-3.5),y:center.y+sin(end.radians)*(r-3.5)))
                    path.addLine(to:CGPoint(x:center.x+cos(end.radians)*(r+3.5),y:center.y+sin(end.radians)*(r+3.5)))
                }
                context.stroke(path,with:.color(palette.accent),style:StrokeStyle(lineWidth:1.5*palette.stroke,lineCap:.butt))
            } else {
                // Riding the rim just outside the track, so the part below the score shows beside the lit arc.
                // Its round ends stay on the track at 0 and 100.
                let width=max(6,9*k), span=Self.spanAngles(range,cap:width/2/(radius+6*k)*degrees)
                var path=Path(); path.addArc(center:center,radius:radius+6*k,startAngle:.degrees(span.from),endAngle:.degrees(span.to),clockwise:false)
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius:3+2*k))
                    layer.stroke(path,with:.color(palette.accent.opacity(0.6*glow)),style:StrokeStyle(lineWidth:width,lineCap:.round))
                }
                context.stroke(path,with:.color(palette.accent.opacity(0.35*glow)),style:StrokeStyle(lineWidth:2,lineCap:.round))
                // A short tick at each end, so the band reads as a measured span (where the cloudiest
                // and clearest models would put the score), not as more glow, even beside a high score.
                let r=radius+6*k, half=max(3,5*k)
                var ends=Path()
                for end in ticks {
                    ends.move(to:CGPoint(x:center.x+cos(end.radians)*(r-half),y:center.y+sin(end.radians)*(r-half)))
                    ends.addLine(to:CGPoint(x:center.x+cos(end.radians)*(r+half),y:center.y+sin(end.radians)*(r+half)))
                }
                context.stroke(ends,with:.color(palette.accent.opacity(0.4+0.4*glow)),style:StrokeStyle(lineWidth:1.2*palette.stroke,lineCap:.round))
            }
        }
        .allowsHitTesting(false)
    }
}
/// The glass rim the arc runs along: a band centred on the arc's radius (26 pt on the standard
/// dial, `DialMetrics`), open at the bottom like the dial itself, so the labels inside never sit on glass.
nonisolated struct DialRing:Shape {
    func path(in rect:CGRect)->Path {
        let side=min(rect.width,rect.height)
        let center=CGPoint(x:rect.midX,y:rect.midY), radius=side/2-DialMetrics.inset(side:side)
        var arc=Path()
        arc.addArc(center:center,radius:radius,startAngle:DialMetrics.rimStart,endAngle:.degrees(540-DialMetrics.rimStart.degrees),clockwise:false)
        return arc.strokedPath(StrokeStyle(lineWidth:DialMetrics.ringWidth(side:side),lineCap:.round))
    }
}
/// The display's frames for one count-up, apart from the dial, from the screen's own display link.
/// Not a `TimelineView` read through `onChange(of: Date)`: when the page changed under a running count
/// (Tonight's answer settling as places arrive) after a slow frame, the timeline handed its change two
/// dates in one update ("onChange(of: Date) action tried to update multiple times per frame"). The link
/// calls once per frame from outside the view update, up to ProMotion's 120 Hz. Equal by the count's
/// start alone: `tick` reads the dial's score, so a new score mid-count changes nothing here.
private struct CountFrames: View, Equatable {
    let start: Date
    let tick: (Date)->Void
    @State private var link=FrameLink()
    nonisolated static func ==(a:CountFrames,b:CountFrames)->Bool { a.start==b.start }
    var body: some View {
        Color.clear
            .onAppear { tick(.now); link.start(until:start.addingTimeInterval(Self.longest)) { tick(.now) } }
            .onDisappear { link.stop() }
    }
    /// No count runs longer than a perfect score's, plus the grace in which a late frame lands it.
    nonisolated static let longest=CelestialGauge.duration(score:100)+CelestialGauge.landingGrace+0.5
}
/// One display link, running from `start` until `stop`, or by itself until its deadline passes or this
/// object goes (a view torn down without `onDisappear`): the link holds only a weak `FrameTarget`, so
/// the view's state owns this object and the link never keeps it, or 120 Hz frames, alive.
@MainActor private final class FrameLink {
    private var link: CADisplayLink?
    private var frame: (()->Void)?
    private var until=Date.distantPast
    func start(until:Date,_ frame: @escaping ()->Void) {
        stop()
        self.frame=frame; self.until=until
        let link=CADisplayLink(target:FrameTarget(self),selector:#selector(FrameTarget.step))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:120,preferred:120)
        link.add(to:.main,forMode:.common)
        self.link=link
    }
    func stop() { link?.invalidate(); link=nil; frame=nil }
    fileprivate func step() {
        guard Date.now<until else { stop(); return }
        frame?()
    }
}
/// The display link's target: hands each frame to its `FrameLink` while that lives, and ends the link once it is gone.
@MainActor private final class FrameTarget: NSObject {
    private weak var owner: FrameLink?
    init(_ owner: FrameLink) { self.owner=owner }
    @objc func step(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.step()
    }
}
/// The score reveals seen this session, by `key`: in memory only, empty at every launch. A key is
/// added only when a count-up lands in front of the person, never when it is held or cut short.
@MainActor enum ScoreReveals {
    static var seen: Set<String>=[]
    /// "park|night|score": a new score for the same night (a forecast arriving) is a new answer.
    nonisolated static func key(parkID:String,night:String,score:Int)->String { "\(parkID)|\(night)|\(score)" }
    /// Every reveal reports how it ended here; only a count-up that landed marks its key.
    static func note(_ key:String?,plan:CelestialGauge.RevealPlan,landed:Bool) {
        guard let key, plan == .odometer, landed else { return }
        seen.insert(key)
    }
}
/// VoiceOver's sentence for the dial, kept until its inputs change. A plain reference held in
/// `@State`, so remembering it never invalidates the view.
@MainActor private final class SpokenLabel {
    struct Inputs: Equatable { let score: Int; let hasForecast: Bool; let basis: String?; let range: ClosedRange<Int>? }
    private var inputs: Inputs?
    private var cached=""
    func text(for new:Inputs,_ build:(Inputs)->String)->String {
        if new != inputs { inputs=new; cached=build(new) }
        return cached
    }
}
/// Which night the track draws, by park and sunset: the same night keeps its drawing as "now" moves along it.
private struct NightFace: Hashable { let park: String; let sunset: Date }
/// What restarts a reveal: a new score, or the hold lifting or falling.
nonisolated struct RevealTrigger: Equatable, Sendable { let score: Int; let held: Bool }
private struct RevealHeldKey: EnvironmentKey { static let defaultValue=false }
extension EnvironmentValues {
    /// Set over the tabs while onboarding or first light covers them: Tonight's unseen reveal waits
    /// for the person instead of playing behind a sheet.
    var nyxRevealHeld: Bool { get { self[RevealHeldKey.self] } set { self[RevealHeldKey.self]=newValue } }
}
#Preview("Pristine") { CelestialGauge(score:94).background(.black) }
#Preview("No forecast • still • AX5") { CelestialGauge(score:82,hasForecast:false).environment(\.nyxReduceMotion,true).dynamicTypeSize(.accessibility5).background(.black) }
#Preview("Poor") { CelestialGauge(score:23).background(.black) }
#Preview("Good • Fair") { HStack { CelestialGauge(score:65);CelestialGauge(score:45,hasForecast:false) }.environment(\.nyxReduceMotion,true).background(.black) }
#Preview("Small dial • labels below") { CelestialGauge(score:88).frame(width:188).environment(\.nyxReduceMotion,true).background(.black) }
#Preview("Model range") { CelestialGauge(score:84,range:76...92).background(.black) }
#Preview("Model range • still") { CelestialGauge(score:84,range:76...92).environment(\.nyxReduceMotion,true).background(.black) }
#Preview("Model range • contrast hairline") { CelestialGauge(score:84,range:76...92).environment(\.nyx,NyxPalette(nightVision:false,highContrast:true)).environment(\.nyxReduceMotion,true).background(.black) }
#Preview("Held • waiting") { CelestialGauge(score:94,revealKey:"preview|2026-10-08|94").environment(\.nyxRevealHeld,true).background(.black) }
#Preview("Tonight's framing • models' range") { CelestialGauge(score:85,range:73...96).frame(height:240).padding(.horizontal,24).background(.black) }
#Preview("Silent example • 176 pt") { CelestialGauge(score:94,haptics:false).frame(height:176).background(.black) }
#Preview("Night vision") { CelestialGauge(score:91).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).background(.black) }
#Preview("The night • tonight at the starting park") { let m=PlanModel();if let p=m.home { let n=m.night(p);CelestialGauge(score:n.score.value,hasForecast:n.score.hasForecast,night:m.ring(n)).frame(height:240).environment(\.nyxReduceMotion,true).background(.black) } }
#Preview("The night • a week on • night vision") { let m=PlanModel();if let p=m.home { let n=m.night(p,on:p.date(m.tonight(p),addingDays:7));CelestialGauge(score:n.score.value,hasForecast:n.score.hasForecast,night:m.ring(n)).frame(height:240).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).environment(\.nyxReduceMotion,true).background(.black) } }
#Preview("The night • Increase Contrast • AX5") { let m=PlanModel();if let p=m.home { let n=m.night(p);CelestialGauge(score:n.score.value,hasForecast:n.score.hasForecast,night:m.ring(n)).environment(\.nyx,NyxPalette(nightVision:false,highContrast:true)).dynamicTypeSize(.accessibility5).environment(\.nyxReduceMotion,true).background(.black) } }
#Preview("Bold Text strokes") { CelestialGauge(score:72).environment(\.nyx,NyxPalette(nightVision:false,highContrast:false,boldText:true)).environment(\.nyxReduceMotion,true).background(.black) }
#if DEBUG
/// `-nyx-screen gauge`: Tonight's 240 pt dial for frame-by-frame checks of a sweep.
/// `-nyx-state overtake`: a cached 81 counting up is overtaken by a computed 97 after 0.5 s.
/// `-nyx-state sweep`: 97 counts up, then sweeps down to 72 and back up to 92 (both cross a band).
/// `-nyx-state settle`: a score already revealed this session settles in 0.35 s.
/// `-nyx-state scrub`: 97 counts up, then a new score every 110 ms, as a finger scrubbing the
/// river past one night a detent, down across two bands and back.
/// `-nyx-gauge-frame pad | park`: the iPad hero's 300 pt framing, or the park page's (no height).
/// `-nyx-state range -nyx-gauge-range 90-100 -nyx-gauge-score 98`: a settled score with the models'
/// range around it, for the ends near the top of the dial.
struct DebugGaugeSweep: View {
    @State private var score=81
    @State private var shown=true
    var body: some View {
        VStack {
            if shown {
                let framing=DebugScenario.text("-nyx-gauge-frame")
                CelestialGauge(score:score,revealKey:ScoreReveals.key(parkID:"debug",night:"2026-10-09",score:score),range:Self.range)
                    .frame(height:framing == "park" ? nil : framing == "pad" ? 300 : 240).frame(maxWidth:.infinity).padding(.horizontal,24)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity).background(NightBackground())
        .task {
            switch DebugScenario.state {
            case "sweep":
                score=97
                try? await Task.sleep(for:.seconds(2.5)); score=72
                try? await Task.sleep(for:.seconds(2)); score=92
            case "scrub":
                score=97
                try? await Task.sleep(for:.seconds(2.5))
                for next in [95,93,90,88,85,83,80,77,74,71,68,66,69,73,78,84,89,91,94] {
                    score=next; try? await Task.sleep(for:.milliseconds(110))
                }
            case "range":
                score=Int(DebugScenario.text("-nyx-gauge-score") ?? "") ?? 98
            case "settle":
                ScoreReveals.seen.insert(ScoreReveals.key(parkID:"debug",night:"2026-10-09",score:94))
                shown=false; score=94
                try? await Task.sleep(for:.seconds(1.5)); shown=true
            default:
                try? await Task.sleep(for:.seconds(0.5)); score=97
            }
        }
    }
    private static var range: ClosedRange<Int>? {
        guard DebugScenario.state == "range" else { return nil }
        let ends=(DebugScenario.text("-nyx-gauge-range") ?? "90-100").split(separator:"-").compactMap { Int($0) }
        guard ends.count == 2, ends[0] <= ends[1] else { return nil }
        return ends[0]...ends[1]
    }
}
#endif
