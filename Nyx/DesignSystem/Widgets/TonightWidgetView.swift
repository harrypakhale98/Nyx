import AppIntents
import CoreLocation
import SwiftUI
import WidgetKit

struct TonightEntry:TimelineEntry {
    let date:Date
    let night:Night?
    let nightVision:Bool
    /// Tonight and the six nights after it at the same park, for the medium widget.
    var week:[Night]=[]
    /// The large widget's calendar of nights at the shown park.
    var month:NightPlanner.Month?=nil
    /// Which saved park is shown (1-based, in order of tonight's score) and how many there are.
    var position=0
    var savedCount=0
    /// Rises in the Smart Stack around dusk on a Good or better night.
    var relevance:TimelineEntryRelevance?=nil
    /// The shown park's closure, as the app words it beside the score (from the snapshot).
    var closure:String?=nil
    /// Where no closure stands, the shown park's danger alert (`SavedSkySnapshot.danger`): the face's first note.
    var danger:String?=nil
    /// No park update covered the shown national park, so its closures are not known (`SavedSkySnapshot.closuresUnchecked`).
    var unchecked=false
    /// The clouds the shown place's score counts are old (`CloudSource.faceOld`), as Tonight and the watch say.
    var cloudsOld=false
    /// "Cloud forecasts" is off in Your privacy: an old forecast names the switch instead of asking to refresh.
    var forecastsOff=false
    /// The shown place is a saved spot whose clouds Nyx does not fetch (`SavedSkySnapshot.spotCloudsOff`):
    /// its old forecast asks for nothing.
    var spotCloudsOff=false
    /// Set to a saved spot or world place that is no longer saved: its name ("" when unknown). The
    /// widget says so, rather than showing another place under the setting's name.
    var unsaved:String?=nil
    /// The large widget's next meteor shower, in its peak week (`TonightTimeline.shower`): its line takes the month's best
    /// night's place under the month, and the spoken summary says it whole.
    var shower:ShowerPlan.Row?=nil
    /// The night the previous and next buttons moved to, as nights after tonight (0 is tonight).
    var offset=0
    /// This widget's setting and size (`WidgetNightStep.scope`), where it offers previous and next
    /// night (medium and large); nil elsewhere, and the face stays on tonight.
    var stepScope:String?=nil
    /// Which "next saved place" choice this widget's button moves (`TonightTimeline.selectionScope`);
    /// nil where there is none to move (the gallery).
    var selectionScope:String?=nil
    /// The night on the face: tonight, or the night of the week the buttons moved to.
    var shown:Night? { offset>0 && offset<week.count ? week[offset] : night }
    /// What a face says under the score where it has room, in the order the watch's faces use
    /// (`FaceNote`): a danger alert (never beside a closure, which has its own line), then closures not
    /// checked, then an old forecast.
    var notes:[FaceNote] {
        FaceNote.notes(cloudsOld:cloudsOld,dataDiffers:false,forecastsOff:forecastsOff,spotCloudsOff:spotCloudsOff,
                       danger:shownDanger,unchecked:closure == nil && unchecked)
    }
    /// The danger alert the face shows, only where no closure stands.
    var shownDanger:String? { closure == nil ? danger : nil }
    /// What stands beside the score about getting in, in the order every device uses (`AccessLine`): that the
    /// park closes every night, then its closure or danger alert. A face with one line draws the first, one
    /// with two the first two. "Closures not checked", last in that order, is the first of the notes after it.
    var access:[AccessLine] { night.map { AccessLine.lines($0.park,closure:closure,danger:shownDanger) } ?? [] }
    /// The night on the face carries a soft plate in the week's column or the month's cell, tonight
    /// included, wherever night buttons can move it.
    func marks(_ candidate:Night)->Bool { stepScope != nil && candidate.id == shown?.id }
    /// What a tap on the face opens: the place on the night the face shows (`nyx://park/<id>?night=`)
    /// when that is a night ahead, so the app opens on the score the widget showed; the place
    /// itself on tonight; Tonight with nothing saved.
    static func link(face:Night?,tonight:Night?)->URL? {
        guard let face else { return URL(string:"nyx://tonight") }
        if let tonight, face.id != tonight.id { return URL(string:"nyx://park/\(face.park.id)?night=\(face.park.isoDay(face.id))") }
        return URL(string:"nyx://park/\(face.park.id)")
    }
}
/// Builds Tonight entries from the shared snapshot. Each night's sky is computed once and reused
/// across entries; the large widget's month (35 nights with shower and eclipse marks) once per night.
struct TonightTimeline {
    let snapshot:SavedSkySnapshot?
    let large:Bool
    /// A park the widget was set to; nil follows the darkest saved park.
    let pinned:Park?
    /// The widget was set to a place no longer saved (its name, or ""): every entry says so.
    var unsaved:String?=nil
    /// The widget's setting and size, where it offers previous and next night (`WidgetNightStep`).
    var stepScope:String?=nil
    /// Where the widgets keep each setting and size's night (the App Group; a test's own suite).
    var stepDefaults:UserDefaults=SharedSettings.defaults
    /// The widget gallery's preview, which keeps no choice of its own.
    var preview=false
    /// Which "next saved place" choice a widget that follows the saved places reads (`WidgetSelection`):
    /// one per size that draws the button, shared by every widget of that size that follows the saved
    /// places (WidgetKit names no single widget). Medium and large are told by their night buttons'
    /// scope, the extra large sizes by `large` without one. Nil for the small and Lock Screen widgets,
    /// which have no button and always show the darkest.
    var selectionScope:String? {
        guard pinned == nil, !preview else { return nil }
        if let stepScope { return stepScope }
        return large ? WidgetNightStep.scope(place:nil,family:"extraLarge") : nil
    }
    private var skies:[String:SkyConditions]=[:]
    private var months:[String:NightPlanner.Month]=[:]
    /// The next meteor shower's place for the large widget, worked out once for each night the timeline crosses, and again
    /// once a place's true darkness is over (`shower`).
    private var showers:[String:ShowerPlan.Row?]=[:]
    /// Built once: the snapshot's forecasts and the usual clouds it carries.
    private let planner:NightPlanner
    init(snapshot:SavedSkySnapshot?,large:Bool,pinned:Park?=nil,unsaved:String?=nil) {
        self.snapshot=snapshot; self.large=large; self.pinned=pinned; self.unsaved=unsaved
        planner=snapshot?.planner ?? NightPlanner(forecasts:[:])
    }
    /// The sky is fixed; the score is taken at the entry's date (its forecast never expires; it fades by lead time).
    private mutating func night(_ park:Park,_ evening:Date,at date:Date)->Night { planner.night(park,sky:sky(park,evening),now:date) }
    private mutating func sky(_ park:Park,_ evening:Date)->SkyConditions {
        let key="\(park.id)-\(evening.timeIntervalSince1970)"
        let sky=skies[key] ?? AstronomyEngine().conditions(for:park,on:evening)
        skies[key]=sky
        return sky
    }
    mutating func entry(at date:Date)->TonightEntry {
        if let unsaved { return TonightEntry(date:date,night:nil,nightVision:SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey),unsaved:unsaved) }
        let parks=pinned.map { [$0] } ?? snapshot?.parks ?? []
        let tonight=parks.map { night($0,$0.currentNight(at:date),at:date) }
        // A widget set to one park shows that park; otherwise the darkest saved park (or the one "next" moved to).
        let shown=pinned == nil ? WidgetSelection.pick(tonight,scope:selectionScope,defaults:stepDefaults) : tonight.first
        let week=shown.map { first in (0..<WidgetNightStep.nights).map { night(first.park,first.park.date(first.id,addingDays:$0),at:date) } } ?? []
        // The night the buttons moved to, read for each entry: one past the shown place's sunrise is tonight again.
        let offset=stepScope.flatMap { scope in shown.map { WidgetNightStep.offset(scope:scope,park:$0.park.id,tonight:$0.id,defaults:stepDefaults) } } ?? 0
        var month:NightPlanner.Month?
        if large, let shown {
            // Recomputed when the night turns over. A forecast fades by how far ahead it was made,
            // not by the entry's date, so the month is the same all night.
            let key="\(shown.park.id)-\(shown.id.timeIntervalSince1970)"
            month=months[key] ?? planner.month(shown.park,at:date)
            months[key]=month
        }
        let shower=large ? self.shower(parks,at:date,month:month) : nil
        let relevance=NightPlanner.relevance(at:date,nights:tonight)
        let place=shown?.park
        let old=place.map { CloudSource.faceOld($0,forecast:snapshot?.forecasts[$0.id]?.updated,layers:snapshot?.details?[$0.id]?.layers?.updated,at:date) } ?? false
        return TonightEntry(date:date,night:shown,nightVision:SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey),week:week,month:month,
                            position:pinned == nil ? shown.map { WidgetSelection.position(of:$0,in:tonight) } ?? 0 : 0,savedCount:pinned == nil ? parks.count : 0,
                            relevance:TimelineEntryRelevance(score:relevance.score,duration:relevance.duration),
                            closure:shown.flatMap { snapshot?.closures[$0.park.id] },danger:place.flatMap { snapshot?.danger($0) },
                            // Before any snapshot (the app not opened since install) nothing is checked: a national park says so.
                            unchecked:place.map { p in snapshot.map { $0.closuresUnchecked(p) } ?? (p.nps != nil) } ?? false,
                            cloudsOld:old,forecastsOff:snapshot?.forecastsOff ?? false,
                            spotCloudsOff:place.map { snapshot?.spotCloudsOff($0) ?? false } ?? false,shower:shower,offset:offset,stepScope:shown == nil ? nil : stepScope,
                            selectionScope:shown == nil ? nil : selectionScope)
    }
    /// The next meteor shower among the places the widget weighs (the saved ones, or the one it is set to), for the large
    /// widget's line: the place `ShowerPlanner` recommends, only while the peak's night is one of the coming seven, as on Apple Watch,
    /// and only where nothing about getting in stands beside it that the line has no room for (a closure or danger alert at a
    /// place other than the one on the face). Worked out once for each night of the places it weighs and again once a place's
    /// true darkness is over (`ShowerPlanner.isOver`), when the iPhone's answer moves on too; never for each entry. From the
    /// nights the timeline already has: the month's, then each sky worked out once (`sky`).
    private mutating func shower(_ parks:[Park],at date:Date,month:NightPlanner.Month?)->ShowerPlan.Row? {
        let key=parks.map { park in
            let tonight=park.currentNight(at:date)
            return "\(park.id)@\(Int(tonight.timeIntervalSince1970))"+(ShowerPlanner.isOver(sky(park,tonight),at:date) ? "+" : "")
        }.joined(separator:",")
        if let kept=showers[key] { return kept }
        let closures=snapshot?.closures ?? [:]
        let dangers=Dictionary(parks.compactMap { park in snapshot?.danger(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
        let held=Dictionary((month?.nights ?? []).compactMap { $0 }.map { ("\($0.park.id)@\($0.id.timeIntervalSince1970)",$0) },uniquingKeysWith:{ first,_ in first })
        let plan=ShowerPlanner.plan(parks,at:date,closures:closures,dangers:dangers) { park,evening in
            held["\(park.id)@\(evening.timeIntervalSince1970)"] ?? night(park,evening,at:date)
        }
        var row:ShowerPlan.Row?
        if let plan,plan.state == .places,let best=plan.recommended {
            let ahead=best.park.calendar.dateComponents([.day],from:best.park.currentNight(at:date),to:plan.peakNight(at:best.park)).day ?? -1
            let shownPark=month?.nights.compactMap { $0 }.first?.park.id
            if (0..<7).contains(ahead),best.park.id == shownPark || best.access(inList:false).isEmpty { row=best }
        }
        showers[key]=row
        return row
    }
    /// When the clouds each park the widget can show counts turn old (`CloudSource.lifetime` after they
    /// were issued, as `CloudSource.faceOld` reads them), between `start` and `end`: an entry then puts
    /// "No recent forecast" on the face on time, not up to an hour late. As the watch's faces do
    /// (`WatchTimeline.ageMoments`).
    func ageMoments(from start:Date,to end:Date)->[Date] {
        guard unsaved == nil else { return [] }
        return (pinned.map { [$0] } ?? snapshot?.parks ?? []).compactMap { park in
            CloudSource.issued(park,forecast:snapshot?.forecasts[park.id]?.updated,layers:snapshot?.details?[park.id]?.layers?.updated)?.addingTimeInterval(CloudSource.lifetime)
        }.filter { $0>start && $0<end }
    }
    /// When true darkness ends at each park the large widget weighs for a meteor shower, between `start` and `end`: that night
    /// no longer counts (`ShowerPlanner.isOver`), so the line moves on then, not at sunrise. Only around a peak: the night
    /// before the peak's ends less than two days before it. A night with no true darkness ends at sunrise, where
    /// `turnovers` has its entry.
    mutating func showerMoments(from start:Date,to end:Date)->[Date] {
        guard large,unsaved == nil,ShowerPlanner.returns(at:start).contains(where:{ $0.peak.timeIntervalSince(end)<2*86400 }) else { return [] }
        return (pinned.map { [$0] } ?? snapshot?.parks ?? []).flatMap { park in
            (0..<2).compactMap { sky(park,park.date(park.currentNight(at:start),addingDays:$0)).darkEnd }
        }.filter { $0>start && $0<end }
    }
    /// When each park the widget can show moves on to its next night (`Park.nightTurnovers`).
    func turnovers(from start:Date,to end:Date)->[Date] {
        guard unsaved == nil else { return [] }
        return (pinned.map { [$0] } ?? snapshot?.parks ?? []).flatMap { $0.nightTurnovers(from:start,to:end) }
    }
    /// Dusk windows of Good or better nights across the saved parks (or the set park), `nights` nights from `start`.
    mutating func duskWindows(from start:Date,nights count:Int)->[DateInterval] {
        guard unsaved == nil else { return [] }
        return (pinned.map { [$0] } ?? snapshot?.parks ?? []).flatMap { park in
            (0..<count).compactMap { offset in NightPlanner.duskWindow(night(park,park.date(park.currentNight(at:start),addingDays:offset),at:start)) }
        }.filter { $0.end>start }
    }
}
/// The Moon on a Home Screen widget (Tonight and Moon): the app's picture of that night where it has
/// drawn one (a week ahead, for saved parks), else the vector Moon rendered here, never another night's phase.
/// An image either way: a tinted or clear Home Screen keeps an image's light and dark, and
/// flattens a drawn disc to a solid one, a full Moon beside "80% lit". The glow reaches past the disc, so the
/// picture is drawn with room for it and shown that much larger; the disc keeps the view's frame.
struct WidgetMoon:View {
    let phase:MoonPhase
    let southern:Bool
    let park:String?
    let night:Date?
    let side:CGFloat
    let palette:NyxPalette
    @Environment(\.displayScale) private var scale
    var body:some View {
        if let image=rendered(scale:scale) {
            Image(uiImage:image).resizable().widgetAccentedRenderingMode(.accentedDesaturated).scaledToFit()
                .scaleEffect(Self.room).accessibilityIgnoresInvertColors()
        } else { disc.accessibilityIgnoresInvertColors() }
    }
    private var disc:some View { MoonDisc(illumination:phase.illumination,waxing:phase.waxing,southern:southern).environment(\.nyx,palette) }
    private var picture:UIImage? {
        guard let park,let night,let url=SharedSettings.moonImage(park:park,night:night) else { return nil }
        return UIImage(contentsOfFile:url.path)
    }
    /// The picture's side against the disc's: the whole of `MoonDisc`'s glow fits, and its edge is clear.
    static let room=1.8
    func rendered(scale:CGFloat)->UIImage? {
        // The app's picture lies over the vector disc, which glows around it. Cut round, so one drawn
        // before its own glow was left out shows no square.
        let renderer=ImageRenderer(content:disc.overlay { if let picture { Image(uiImage:picture).resizable().clipShape(.circle) } }
            .frame(width:side,height:side).frame(width:side*Self.room,height:side*Self.room))
        renderer.scale=scale
        return renderer.uiImage
    }
}
/// What the Tonight control shows ("Tonight 93", the park) and opens.
struct TonightControlValue:Sendable {
    let parkID:String?
    let name:String?
    let score:Int?
    let symbol:String
    /// The first line about getting in, when the park has one (`AccessLine`).
    var access:AccessLine?=nil
    init(parkID:String?,name:String?,score:Int?,symbol:String,access:AccessLine?=nil) {
        self.parkID=parkID; self.name=name; self.score=score; self.symbol=symbol; self.access=access
    }
    /// The control's second line: the park, and its closure in the Park Service's words where it has
    /// one ("Joshua Tree · Keys View Road closed at night"), cut by the control if it must be. A control
    /// is drawn from its text and symbol alone, with no label of its own for VoiceOver, so the
    /// closure is said in words beside the warning glyph rather than left to the glyph. A danger alert, or
    /// that the park closes every night, the same way: the first line of `AccessLine`.
    var subtitle:String {
        guard let name else { return String(localized:"Save a place") }
        guard let closure=access?.text else { return name }
        return String(localized:"\(name) · \(closure)")
    }
    /// The night sky's mark, never the phase: a control takes only a symbol, and iOS draws the phase symbols
    /// the right way round in the Lock Screen's corner and backwards in Control Center.
    static let sky="moon.stars"
    /// Set to a place no longer saved: it says so, and a tap opens Nyx.
    static let unsaved=TonightControlValue(parkID:nil,name:String(localized:"No longer saved"),score:nil,symbol:"mappin.slash")
    /// The set park's night, else the darkest saved park's (`NightPlanner.best`, as everywhere);
    /// no score before any park is saved. Never the park the widget's "next" button moved to: the
    /// control answers "where is darkest tonight", whatever a widget is showing. Darkest is the sky
    /// alone: a closure there never moves the answer, and takes the symbol's place, as on
    /// the Lock Screen's inline widget; so does a danger alert, or that the park closes every night. The Lock Screen's
    /// corner and the small control show the symbol alone, so it is the ring's (`AccessLine.ringSymbol`).
    init(snapshot:SavedSkySnapshot?,pinned:Park?,now:Date) {
        let planner=snapshot?.planner ?? NightPlanner(forecasts:[:])
        let parks=pinned.map { [$0] } ?? snapshot?.parks ?? []
        guard let night=NightPlanner.best(parks.map { planner.night($0,on:$0.currentNight(at:now),now:now) }) else {
            self.init(parkID:nil,name:nil,score:nil,symbol:Self.sky); return
        }
        let closure=snapshot?.closures[night.park.id]
        let access=AccessLine.lines(night.park,closure:closure,danger:closure == nil ? snapshot?.danger(night.park) : nil).first
        self.init(parkID:night.park.id,name:night.park.shortName,score:night.score.value,symbol:access?.ringSymbol ?? Self.sky,access:access)
    }
}
/// A widget set to a place no longer saved (a spot deleted, a place abroad unsaved): it names the
/// place and says what to do, in every family, rather than quietly showing another place. Shared
/// by the Tonight and Moon widgets, so both say it in the same words.
struct UnsavedPlaceFace:View {
    let name:String
    let family:WidgetFamily
    let muted:Color
    var body:some View {
        let spoken=Self.summary(name)
        if family == .accessoryInline {
            Label("No longer saved",systemImage:"mappin.slash").summarized(spoken)
        } else if family == .accessoryCircular {
            ZStack { AccessoryWidgetBackground(); Image(systemName:"mappin.slash").font(.title3) }.summarized(spoken)
        } else if family == .accessoryRectangular {
            VStack(alignment:.leading,spacing:2) {
                Label("No longer saved",systemImage:"mappin.slash").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                if !name.isEmpty { Text(verbatim:name).font(.caption).lineLimit(1) }
            }.frame(maxWidth:.infinity,alignment:.leading).dynamicTypeSize(.small ... .xxxLarge).summarized(spoken)
        } else {
            ViewThatFits(in:.vertical) {
                VStack(alignment:.leading,spacing:8) {
                    Image(systemName:"mappin.slash").foregroundStyle(muted)
                    Text(Self.title(name)).font(.system(.subheadline,design:.serif)).fixedSize(horizontal:false,vertical:true)
                    Text("Save it again in Nyx, or edit the widget to choose another place.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }.overSky()
                Text(Self.title(name)).font(.caption).dynamicTypeSize(.small ... .xxxLarge).fixedSize(horizontal:false,vertical:true).overSky()
            }.frame(maxWidth:.infinity,alignment:.leading).summarized(spoken)
        }
    }
    /// "Eifel is no longer saved in Nyx.", or without a name when the setting kept none.
    static func title(_ name:String)->String {
        name.isEmpty ? String(localized:"This place is no longer saved in Nyx.") : String(localized:"\(name) is no longer saved in Nyx.")
    }
    static func summary(_ name:String)->String {
        title(name)+" "+String(localized:"Save it again in Nyx, or edit the widget to choose another place.")
    }
}
struct TonightWidgetView:View {
    @Environment(\.widgetFamily) private var systemFamily
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.legibilityWeight) private var legibility
    var previewFamily:WidgetFamily?=nil
    private var family:WidgetFamily { previewFamily ?? systemFamily }
    let entry:TonightEntry
    /// "Closes at night", where the whole line does not fit under the park's name; named here so a test can see where it stands.
    var closingShort=NightGate.shortLine
    /// Whether the stars fade under the words (`shadesSky`): on the live widget, which draws `WidgetSky` behind them, and
    /// wherever a picture asks for it; a preview family drawn alone has no sky to fade.
    var shadesStars:Bool?=nil
    private var shaded:Bool { (shadesStars ?? (previewFamily == nil)) && !tinted && !WidgetSky.accessory(family) }
    /// StandBy at night, tinted Home Screens and the Lock Screen draw the widget in one tint from
    /// its luminance. There, Nyx speaks in white and opacity only (amber and red would read as
    /// mid-grey) and leaves the night-vision red to the system.
    private var tinted:Bool { renderingMode != .fullColor }
    /// The app's night look: its red (brighter by choice or under Increase Contrast), contrast and Bold Text.
    private var look:NightLook { NightLook(contrast:contrast,legibility:legibility,nightVision:entry.nightVision && !tinted) }
    private var nightVision:Bool { look.nightVision }
    private var ink:Color { tinted ? .white : look.ink }
    private var accent:Color { tinted ? ink : look.accent }
    private var muted:Color { tinted ? ink.opacity(look.mutedOpacity) : look.muted }
    /// Rings and outlines grow with Bold Text and Increase Contrast, as in the app (`NyxPalette.stroke`).
    private var palette:NyxPalette { look.palette }
    /// The warning glyph's warm red in full colour, as in the app (`NyxPalette.cautionColor`); ink in
    /// night vision and on tinted faces, where the system draws the accented group in its own tint.
    private var caution:Color { tinted || nightVision ? ink : NyxPalette.cautionColor }
    var body:some View {
        content.foregroundStyle(ink).shadesSky(shaded)
            // The real stars over the place on the night the face shows, and a tap opens that night.
            .containerBackground(for:.widget) { WidgetSky(seed:entry.night?.park.id ?? "nyx",ink:ink,night:faceNight,nightVision:nightVision) }
            .widgetURL(TonightEntry.link(face:faceNight,tonight:entry.night))
    }
    /// The night the face shows: the one the night buttons moved to where they are drawn (medium
    /// outside accessibility sizes, large), else tonight.
    private var faceNight:Night? {
        let steps=entry.stepScope != nil && (family == .systemLarge || family == .systemMedium && !entry.week.isEmpty && !typeSize.isAccessibilitySize)
        return steps ? entry.shown : entry.night
    }
    /// iPad's portrait extra-large widget (iOS 27): tonight above the month.
    private var portraitXL:Bool {
        if #available(iOS 27.0,*) { return family == .systemExtraLargePortrait }
        return false
    }
    /// Each layout tried keeps its type to itself (`ownType`): the small widget holds over thirty of them.
    @ViewBuilder private var content:some View {
        if let night=entry.night {
            if family == .accessoryInline {
                // Above the clock: "☾ 94 Joshua Tree", tonight's phase as the symbol, or in its place the sign of
                // the first line about getting in (a closure's warning, a danger alert's outline). That the park
                // closes every night is said in words, as its sign alone would read as a locked phone:
                // this widget can follow any place, so the name stays, and the spoken summary says it in full.
                Label {
                    if let line=entry.access.first, line == .closesAtNight { Text(ClosureLine.inline(score:night.score.value,closure:line.text)) }
                    else { Text(verbatim:"\(night.score.value) \(night.park.shortName)") }
                } icon:{
                    Image(systemName:entry.access.first?.symbol ?? night.sky.moon.symbolName(southern:night.park.latitude<0))
                }.summarized(summary(night))
            } else if family == .accessoryCircular {
                // The Lock Screen ring echoes the app's celestial gauge.
                // The Moon in the ring's opening is tonight's actual phase, or the sign of the first line about
                // getting in (a closure's in the caution colour, the others in ink): the ring keeps the score,
                // the summary says the rest.
                Gauge(value:Double(night.score.value),in:0...100) {
                    if let line=entry.access.first { Image(systemName:line.ringSymbol).foregroundStyle(tone(line)).widgetAccentable() }
                    else { MoonSymbol(night:night) }
                } currentValueLabel: {
                    // Two digits inside a fixed ring: shrink rather than spill over the arc at large sizes.
                    Text("\(night.score.value)").scoreNumeral(.title3,accent:accent).minimumScaleFactor(0.6).widgetAccentable().overSky().modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                }.gaugeStyle(.accessoryCircular).dynamicTypeSize(.small ... .xxxLarge).summarized(summary(night))
            } else if family == .accessoryRectangular {
                // Lock Screen dimensions are fixed: the score is the hero, the band beside it, and a
                // smaller numeral when large text would not fit. A long band ("Gut, frühe Vorschau,
                // Dunst oder Rauch") gives way to its one word (`compactBandLabel`) rather than being
                // cut. A line about getting in (`AccessLine`) stands below, two where the park closes every
                // night and has an alert too; where they cannot fit, the first takes the band's place beside
                // the score (the band stays in the spoken summary) and the second the line below it. The
                // score and the first of them never give way.
                // A note ("Closures not checked") rides under them where it fits, and the band gives way to its one
                // word before the note is left out ("Gut, übliche Bewölkung" takes two lines here). Neither the score nor
                // the band gives way to it at a park that closes every night (`uncheckedGivesWay`).
                ViewThatFits(in:.vertical) {
                    if entry.closure == nil, entry.notes.contains(where:{ $0.danger == nil }) {
                        lockHero(night,numeral:.title,note:true).ownType()
                        if !uncheckedGivesWay {
                            lockHero(night,numeral:.title3,note:true).ownType()
                            lockHero(night,numeral:.title3,shortBand:true,note:true).ownType()
                        }
                    }
                    lockHero(night,numeral:.title).ownType()
                    lockHero(night,numeral:.title3).ownType()
                    lockHero(night,numeral:.title3,shortBand:true).ownType()
                    if entry.access.count>1 { lockHero(night,numeral:.title3,accessBesideScore:true).ownType() }
                    if !entry.access.isEmpty { lockHero(night,numeral:.title3,accessBesideScore:true,second:false).ownType() }
                }.ownType().dynamicTypeSize(.small ... .xxxLarge).summarized(summary(night))
            } else if portraitXL, let month=entry.month, !typeSize.isAccessibilitySize {
                portraitContent(night,month:month).ownType().summarized(summary(night)).overlay(alignment:.topTrailing) { cycleButton(night) }
            } else if family == .systemExtraLarge, let month=entry.month, !typeSize.isAccessibilitySize {
                extraLargeContent(night,month:month).ownType().summarized(summary(night)).overlay(alignment:.topTrailing) { cycleButton(night) }
            } else if family == .systemLarge || family == .systemExtraLarge || portraitXL, let month=entry.month {
                // The night the buttons moved to, else tonight; the "2 of 3" button still counts tonight's places.
                let shown=entry.shown ?? night
                largeContent(shown,month:month).ownType().overlay(alignment:.topTrailing) { cycleButton(night) }
            } else if family == .systemMedium && !entry.week.isEmpty && !typeSize.isAccessibilitySize {
                let shown=entry.shown ?? night
                VStack(alignment:.leading,spacing:6) {
                    HStack(alignment:.top,spacing:14) {
                        // The one spoken summary; the week's marks and the closure line are in it, and the
                        // night buttons beside it stay buttons of their own.
                        // Short of height (109 pt inside on the smaller iPads): the eyebrow and the Moon give way first, then
                        // the score's last points and the basis's wording. The basis line itself (still spoken) leaves only at a
                        // larger text size than the default: it is what keeps the score honest.
                        ViewThatFits(in:.vertical) {
                            homeContent(shown).ownType()
                            compactContent(shown,access:0).ownType()
                            compactContent(shown,access:0,shortBasis:true,size:34).ownType()
                            if typeSize > .large {
                                compactContent(shown,access:0,shortBasis:true,size:34).ownType().dynamicTypeSize(.small ... .large)
                                compactContent(shown,access:0,basis:false,size:34).ownType()
                            }
                        }.ownType().frame(maxWidth:132,alignment:.leading).summarized(summary(shown))
                        // Short of height, the week closes up and its best night's line goes (the ring marks that night), then
                        // the lines under it keep the default text size; none of them leaves.
                        // A closure beside "Park closes at night" gets its second line before any other line here: the week's
                        // scores go first (the dots still size by score; VoiceOver says the week's best and
                        // every night's score, `summary`), then the larger text.
                        // Cut to one line it can lose its verb ("Dunes Drive cl…").
                        ViewThatFits(in:.vertical) {
                            if entry.closure != nil {
                                // Whole: a closure cut on its second line would still seem to fit.
                                weekColumn(shown,tight:false,second:true,whole:true).ownType()
                                weekColumn(shown,tight:true,second:true,whole:true).ownType()
                                weekColumn(shown,tight:true,scores:false,second:true,whole:true).ownType()
                                weekColumn(shown,tight:true,scores:false,second:true,whole:true).ownType().dynamicTypeSize(.small ... .large)
                                weekColumn(shown,tight:true,scores:false,second:true,whole:false).ownType().dynamicTypeSize(.small ... .large)
                            }
                            weekColumn(shown,tight:false).ownType()
                            weekColumn(shown,tight:true).ownType()
                            weekColumn(shown,tight:true,whole:false).ownType().dynamicTypeSize(.small ... .large)
                            // Last, the week's number row goes (Spanish at 273.5 by 109 was half a point too tall without it).
                            weekColumn(shown,tight:true,scores:false,whole:false).ownType().dynamicTypeSize(.small ... .large)
                        }
                    }
                }.ownType().overlay(alignment:.topTrailing) { cycleButton(night) }
            } else {
                // The small widget (and medium at accessibility sizes) has the line about getting in where the
                // eyebrow was: whole on two lines where they fit, else cut by one; the whole of it is in
                // the spoken summary and on the park's page.
                ViewThatFits(in:.vertical) {
                    // The medium widget at accessibility sizes: the words beside the score, on the width a single column
                    // left empty, every line whole; the notes, then what the score rests on, give way first.
                    if family == .systemMedium && typeSize.isAccessibilitySize {
                        besideContent(night,notes:2).ownType()
                        besideContent(night,notes:1).ownType()
                        besideContent(night).ownType()
                        besideContent(night,basis:false).ownType()
                        // Short of height: the band and the name a step smaller, so the words column is wider.
                        besideContent(night,basis:false,tight:true).ownType()
                        // Then the lines about getting in across the whole width, the band and the name beside the score.
                        acrossContent(night).ownType()
                        acrossContent(night,tight:true).ownType()
                        // At the largest sizes, the same at the largest text that fits, before the single column.
                        acrossContent(night,tight:true).ownType().dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        acrossContent(night,tight:true).ownType().dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        acrossContent(night,tight:true).ownType().dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        acrossContent(night,tight:true).ownType().dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    // The notes under the place's name where they fit, else the first; the summary says them all.
                    homeContent(night,access:2,wrap:true,notes:2).ownType()
                    homeContent(night,access:2,wrap:true,notes:1).ownType()
                    // Two lines about getting in: the closure or danger alert keeps its second line here too, or a
                    // later layout that keeps it whole could never be reached. Not where a danger alert is the first line:
                    // here it stands beside the Moon on one line, cut ("Red Flag Wa…"), where a later layout keeps it whole.
                    if !dangerLeads { homeContent(night,access:2,second:true,notes:1).ownType() }
                    // "Closures not checked" matters more than the eyebrow, the score's last few points and how the clouds'
                    // basis is worded: a closed road after a long drive costs more. In this order: the whole reason
                    // ("No recent forecast") in two lines, the smaller score, the reason's one word ("Estimate"), then
                    // no basis at all. The summary always says the whole of it.
                    if !typeSize.isAccessibilitySize { notedContent(night).ownType() }
                    homeContent(night,access:2,wrap:true).ownType()
                    // A closure's or a danger alert's second line matters more than the second line of "Park closes at
                    // night" above it, the score's last few points and how the clouds' basis is worded.
                    if entry.access.count>1 { homeContent(night,access:2,second:true).ownType() }
                    if entry.access.contains(where:{ $0 != .closesAtNight }) {
                        Group {
                            // A closure here is whole, or the layouts further on keep it so.
                            compactContent(night,access:2,wrap:true,shortBasis:true,whole:entry.closure != nil).ownType()
                            compactContent(night,access:2,wrap:true,shortBasis:true,whole:entry.closure != nil,size:34).ownType()
                        }.dynamicTypeSize(typeSize.isAccessibilitySize ? typeSize ... typeSize : .small ... .xxxLarge)
                    }
                    if entry.access.count>1 { homeContent(night,access:2,wrap:true,second:false).ownType() }
                    // A closure outranks "Estimate" (still spoken): one that fits in two lines is never cut to keep it. A danger
                    // alert too long for two lines may be cut; its mark and the spoken summary carry it.
                    if entry.closure != nil {
                        // Whole: a closure cut on its second line would still seem to fit.
                        compactContent(night,access:2,wrap:true,basis:false,whole:true,size:34).ownType()
                        // Their own IDs: ViewThatFits takes no two children with one ID.
                        ForEach(Array(zip(["whole xxxLarge","whole xLarge","whole large"],[DynamicTypeSize.xxxLarge,.xLarge,.large])),id:\.0) { _,most in
                            compactContent(night,access:2,wrap:true,basis:false,whole:true,size:34).ownType().dynamicTypeSize(.small ... most)
                        }
                        compactContent(night,access:2,wrap:true,basis:false,whole:false,size:34).ownType().dynamicTypeSize(.small ... .large)
                    }
                    // Every line about getting in stands, with what the score rests on in a word, before text keeps its size:
                    // a closure left out, or words past the widget's edge, cost more than smaller type.
                    homeContent(night,access:2).ownType()
                    if !entry.access.isEmpty {
                        ForEach(Array(zip(["short xxxLarge","short xLarge","short large"],[DynamicTypeSize.xxxLarge,.xLarge,.large])),id:\.0) { _,most in
                            compactContent(night,access:2,shortBasis:true).ownType().dynamicTypeSize(.small ... most)
                            compactContent(night,access:2,shortBasis:true,size:34).ownType().dynamicTypeSize(.small ... most)
                        }
                    }
                    // A second line about getting in matters more than what the clouds rest on, which is still spoken.
                    if entry.access.count>1 {
                        homeContent(night,access:2,basis:false).ownType()
                        compactContent(night,access:2,basis:false).ownType().dynamicTypeSize(.small ... .xxxLarge)
                    }
                    // Before any line about getting in is left out, what the score rests on gives way (it is still spoken).
                    if !entry.access.isEmpty {
                        compactContent(night,access:2,basis:false,size:34).ownType()
                        ForEach(Array(zip(["bare xxxLarge","bare xLarge","bare large"],[DynamicTypeSize.xxxLarge,.xLarge,.large])),id:\.0) { _,most in
                            compactContent(night,access:2,basis:false,size:34).ownType().dynamicTypeSize(.small ... most)
                        }
                    }
                    homeContent(night,access:1).ownType()
                    // At an accessibility size the note never costs anyone their text size: its smaller faces come last.
                    if typeSize.isAccessibilitySize { notedContent(night).ownType() }
                    // Prefer full Dynamic Type; only a fixed widget footprint needs
                    // the compact fallback. The app's detail remains fully reflowing.
                    compactContent(night).ownType().dynamicTypeSize(.small ... .xxxLarge)
                    // The catalogue's longest names ("Akami-Uapishku-KakKasuak-Mealy Mountains Reserve") ran past the widget's
                    // edges: what the score rests on in a word, then smaller text, then no basis (still spoken). The name stays whole.
                    ForEach(Array(zip(["name xxxLarge","name xLarge","name large"],[DynamicTypeSize.xxxLarge,.xLarge,.large])),id:\.0) { _,most in
                        compactContent(night,shortBasis:true,size:34).ownType().dynamicTypeSize(.small ... most)
                    }
                    compactContent(night,basis:false,size:34).ownType().dynamicTypeSize(.small ... .large)
                    // The very longest on the smallest widget (116 pt inside): the numeral gives up its last points too.
                    // Should even this be taller than the widget, it is cut at the bottom, never at the lines about getting in.
                    compactContent(night,basis:false,size:25).ownType().dynamicTypeSize(.small ... .large).frame(minHeight:0,maxHeight:.infinity,alignment:.top)
                }.ownType().summarized(summary(night))
            }
        } else if let name=entry.unsaved {
            UnsavedPlaceFace(name:name,family:family,muted:muted)
        } else if family == .accessoryInline {
            Label("Save a place in Nyx",systemImage:"moon.stars")
                .summarized(String(localized:"Save a place in Nyx. Your next dark sky will appear here."))
        } else if family == .accessoryCircular {
            ZStack { AccessoryWidgetBackground(); Image(systemName:"moon.stars").font(.title3) }
                .summarized(String(localized:"Save a place in Nyx. Your next dark sky will appear here."))
        } else if family == .accessoryRectangular {
            VStack(alignment:.leading,spacing:2) {
                Label("Nyx",systemImage:"moon.stars").font(.headline)
                Text("Save a place in Nyx").font(.caption).foregroundStyle(muted).lineLimit(2)
            }.frame(maxWidth:.infinity,alignment:.leading).dynamicTypeSize(.small ... .xxxLarge)
                .summarized(String(localized:"Save a place in Nyx. Your next dark sky will appear here."))
        } else {
            ViewThatFits(in:.vertical) {
                VStack(alignment:.leading,spacing:8) {
                    Image(systemName:"moon.stars").foregroundStyle(muted)
                    Text("Save a place in Nyx").font(.system(.subheadline,design:.serif)).fixedSize(horizontal:false,vertical:true)
                    if family != .systemSmall { Text("Your next dark sky will appear here.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true) }
                }.overSky()
                Text("Save a place in Nyx").font(.caption).dynamicTypeSize(.small ... .xxxLarge).fixedSize(horizontal:false,vertical:true).overSky()
            }.summarized(String(localized:"Save a place in Nyx. Your next dark sky will appear here."))
        }
    }
    /// "2 of 3 ›": moves the widget to the next saved park. Only with two or more saved parks, and
    /// only where it fits (medium and large, outside accessibility sizes); a tap anywhere else opens the park.
    @ViewBuilder private func cycleButton(_ night:Night)->some View {
        if entry.savedCount>1, entry.position>0 {
            Button(intent:CycleWidgetParkIntent(scope:entry.selectionScope)) {
                HStack(spacing:3) {
                    Text("\(entry.position) of \(entry.savedCount)").monospacedDigit()
                    Image(systemName:"chevron.forward").fontWeight(.semibold)
                }
                .font(.caption2.weight(.medium)).foregroundStyle(ink)
                .padding(.horizontal,9).padding(.vertical,5)
                .background(ink.opacity(tinted ? 0.22 : 0.13),in:Capsule()).overSky()
                // The capsule stays small in the corner; the tap target reaches 44 by 36 around it.
                .frame(minWidth:44,minHeight:36,alignment:.topTrailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).dynamicTypeSize(.small ... .large)
            .accessibilityLabel("Next saved place")
            .accessibilityValue("Showing \(night.park.shortName), \(entry.position) of \(entry.savedCount)")
            // Voice Control answers to the name and to what the button shows ("2 of 3").
            .accessibilityInputLabels([Text("Next saved place"),Text("\(entry.position) of \(entry.savedCount)")])
        }
    }
    /// The closure's mark takes the caution colour; a danger alert's, and that of a park that closes every
    /// night (a usual pattern, not an alert), are in ink, so amber stays the score's.
    private func tone(_ line:AccessLine)->Color { if case .closure=line { caution } else { ink } }
    /// One line about getting in, as the app shows it beside the score: its mark, and its own words in starlight
    /// ("⚠ Keys View Road closed…" where a line must cut them, never a bare "Closure alert", which read as the whole
    /// park closed when only a road was). The whole of it is in the spoken summary and on the park's page.
    /// Accented as a whole on a tinted face.
    private func accessLabel(_ line:AccessLine,_ font:Font,lines:Int)->some View {
        Label { accessWords(line,lines:lines) } icon:{ accessSign(line) }
            .font(font.weight(.medium)).widgetAccentable().overSky()
    }
    /// "Park closes at night" is fixed words, so on one line it gives way to its short form before it would shrink
    /// (the park's name stands on every face that draws it here), and that shrinks further than a headline does.
    @ViewBuilder private func accessWords(_ line:AccessLine,lines:Int)->some View {
        if line == .closesAtNight, lines == 1 {
            ViewThatFits(in:.horizontal) {
                Text(access:line).lineLimit(1)
                Text(closingShort).lineLimit(1).minimumScaleFactor(Self.leastAccessScale)
            }.foregroundStyle(ink)
        } else {
            // A Park Service alert's words set as English (`Text(access:)`), so a German face never hyphenates them.
            Text(access:line).foregroundStyle(ink).lineLimit(lines).minimumScaleFactor(line == .closesAtNight ? Self.leastAccessScale : 0.85).fixedSize(horizontal:false,vertical:lines>1)
        }
    }
    /// The least a line about getting in shrinks to: 9 pt of caption 2's 11, the smallest text style these lines are
    /// set in, which iOS draws no smaller at any text size. Where even that does not fit, the line wraps or is cut.
    /// A closure or danger alert is drawn under 11 pt only where it would else be cut: every face first tries the
    /// layouts that keep it whole at its own size, in more lines (`whole`).
    static let leastAccessScale:CGFloat=0.82
    /// A closure is never cut where a layout further on keeps it whole.
    private static func whole(_ line:AccessLine)->Bool { if case .closure = line { true } else { false } }
    /// A danger alert is the first line about getting in (a park that is open at night, with no closure).
    private var dangerLeads:Bool { if case .danger = entry.access.first { true } else { false } }
    private func accessSign(_ line:AccessLine)->some View { Image(systemName:line.symbol).foregroundStyle(tone(line)).accessibilityHidden(true) }
    /// The first lines about getting in (`TonightEntry.access`), which a widget must not leave out: one on up to
    /// two lines (`wrap`), two on a line each, or the closure or danger alert of the two on up to two (`second`).
    /// `from` skips those already drawn.
    /// `whole`: a line on two lines takes as many as it needs, so a layout that would cut it does not fit.
    @ViewBuilder private func accessLines(_ font:Font,from first:Int=0,limit:Int=2,wrap:Bool=true,second:Bool=false,whole:Bool=false)->some View {
        let lines=Array(entry.access.prefix(limit)),most=whole ? 9 : 2
        if lines.count>first {
            // A grid, so the words of both start on one edge though their signs differ in width.
            Grid(alignment:.leadingFirstTextBaseline,horizontalSpacing:6,verticalSpacing:1) {
                ForEach(lines.dropFirst(first),id:\.self) { line in
                    GridRow { accessSign(line).overSky().gridColumnAlignment(.center); accessWords(line,lines:lines.count == 1 ? (wrap ? most : 1) : second && line != .closesAtNight ? most : 1).overSky()
                        // The words' column takes the rest of the width, so a line wraps at the widget's edge rather than at
                        // the width a grid measures for it ("Dunes / Loop / closed").
                        .frame(maxWidth:.infinity,alignment:.leading) }
                }
            }.font(font.weight(.medium)).widgetAccentable().frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    /// "Closures not checked" is the first note to draw.
    private var uncheckedLeads:Bool { entry.closure == nil && entry.notes.first(where:{ $0.danger == nil }) == .unchecked }
    /// At a park that closes every night it adds nothing to a place nobody can enter: it stands only where it
    /// costs nothing else on the face, neither a smaller score nor what the score rests on. The summary says it.
    private var uncheckedGivesWay:Bool { uncheckedLeads && entry.access.first == .closesAtNight }
    /// The face's notes (`FaceNote`), muted, one to a line, never cut: `limit` keeps the first ones
    /// where room is short. Nothing with a closure beside the score, which is the line that must show. Never the
    /// danger alert, which `accessLines` draws.
    /// The Lock Screen's band says "usual clouds", so there the reason for them keeps its line (`beside` false).
    @ViewBuilder private func noteLines(_ night:Night,_ font:Font,limit:Int=3,beside basis:Bool=true)->some View {
        let notes=(basis ? night.faceBasis(entry.notes).notes : entry.notes).filter { $0.danger == nil }.prefix(limit)
        if entry.closure == nil, !notes.isEmpty {
            VStack(alignment:.leading,spacing:1) {
                ForEach(notes,id:\.self) { Text($0.short).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true).overSky() }
            }.font(font).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    /// The large widget's one line for the notes, with no danger alert among them (`accessLines`
    /// draws it) and no closure: the first two where both fit whole, else the first alone, never cut
    /// (in two lines where even it is longer than the widget is wide).
    private func sharedNotes(_ night:Night)->[FaceNote] { entry.closure == nil ? night.faceBasis(entry.notes).notes.filter { $0.danger == nil } : [] }
    @ViewBuilder private func sharedNoteLine(_ night:Night)->some View {
        let notes=sharedNotes(night)
        if let first=notes.first {
            ViewThatFits(in:.horizontal) {
                if notes.count>1 { Text(verbatim:notes.prefix(2).map(\.short).joined(separator:" · ")).lineLimit(1) }
                Text(first.short).lineLimit(1)
                Text(first.short).fixedSize(horizontal:false,vertical:true)
            }.font(.caption2).foregroundStyle(muted).overSky()
        }
    }
    /// The small and medium widgets' eyebrow, never cut: spaced capitals where they fit, then a
    /// little smaller (English, as before), then set solid on two lines where one is not enough
    /// ("7 PROCHAINES / NUITS"). Each step is measured whole, where a shrinking single line used to end in "…". Japanese is set solid throughout (`Lettering`).
    private func eyebrow(_ text:LocalizedStringKey)->some View { eyebrow(Text(text)) }
    private func eyebrow(_ text:Text)->some View { EyebrowLine(text:text).foregroundStyle(muted).overSky() }
    /// The band word as the iPhone dial sets it (serif, in ink, a step quieter than the numeral). `whole`: a layout that
    /// would break the word inside does not fit (`WholeWords`); the layouts after it keep it whole.
    private func band(_ night:Night,_ style:Font.TextStyle,whole:Bool=false)->some View {
        WholeWords(night.score.band.label,refuses:whole) { $0.bandWord(style,ink:ink) }.fixedSize(horizontal:false,vertical:true).overSky().modifier(NightTurn(reduceMotion:reduceMotion))
    }
    /// The place's name in serif, on as many lines as it needs; `whole`, as for `band`. Otherwise, in a face's last layouts, a
    /// word wider than the face at this text size ("Hidakasanmyaku-Erimo-Tokachi") is set at the largest size where it fits.
    private func placeName(_ night:Night,_ style:Font.TextStyle,whole:Bool=false)->some View {
        WholeWords(night.park.shortName,refuses:whole,shrinks:!whole) { $0.font(.system(style,design:.serif)) }.fixedSize(horizontal:false,vertical:true).overSky()
    }
    /// What the score rests on ("Early look", "Smoke or haze"), muted, on a line of its own; nothing
    /// on a night with a full forecast.
    /// `keyed` draws the month's hollow dot before it, where the note is also the hollow nights' key
    /// (`keysHollow`), so the same words are not said again at the foot of the month.
    /// `whole`, as for `band`.
    @ViewBuilder private func basisNote(_ night:Night,_ font:Font,keyed:Bool=false,whole:Bool=false)->some View {
        if let note=night.faceBasis(entry.notes).line {
            HStack(alignment:.center,spacing:5) {
                if keyed { Circle().stroke(accent,lineWidth:palette.stroke).frame(width:6,height:6).accessibilityHidden(true) }
                WholeWords(note,refuses:whole) { $0.font(font).foregroundStyle(muted) }.fixedSize(horizontal:false,vertical:true)
            }.overSky().modifier(NightTurn(reduceMotion:reduceMotion))
        }
    }
    /// The band beside a numeral, with the note under it.
    private func bandBeside(_ night:Night,_ style:Font.TextStyle,note:Font,keyed:Bool=false)->some View {
        VStack(alignment:.leading,spacing:0) { band(night,style); basisNote(night,note,keyed:keyed) }
    }
    /// The night on the face rests on the usual clouds and its note says just what the month's key
    /// would ("Cloud forecast unavailable"): the note carries the hollow dot, and the key is not drawn.
    private func keysHollow(_ night:Night,_ month:NightPlanner.Month)->Bool {
        night.basis == .usual && night.sky.darkHours > 0 && night.smokeLabel == nil && night.standaloneBasisLabel != nil && night.standaloneBasisLabel == hollowLabel(month)
    }
    /// The hollow nights' key at the foot of the month, unless the score's own note is the key (`keysHollow`).
    private func hollowKey(_ month:NightPlanner.Month,night:Night)->String? { keysHollow(night,month) ? nil : hollowLabel(month) }
    /// The month's best night under the grid: its day and score, or, when it is the night the face
    /// already scores, "tonight" (as `WeekBest` says it), so the numeral is not given twice.
    static func bestLine(_ top:Night,shown:Night,tonightShown:Bool)->String {
        guard top.id == shown.id else { return String(localized:"Best: \(top.park.dayLabel(top.id)) · \(top.score.value)") }
        return tonightShown ? String(localized:"Best: tonight") : String(localized:"Best: this night")
    }
    /// The month grid's key for its hollow nights, in the words the app gives the first of them
    /// (`Night.basisLabel`): "Cloud forecast unavailable" when a forecast should reach it, else
    /// "No cloud forecast yet". Nil when every night has clouds.
    private func hollowLabel(_ month:NightPlanner.Month)->String? {
        month.nights.compactMap { $0 }.first { $0.basis == .usual }?.basisLabel
    }
    /// The Lock Screen rectangle: the park, then the score as the hero with its band beside it,
    /// then the lines about getting in (`AccessLine`). `accessBesideScore` puts the first in the band's place,
    /// with the second below it (`second`); `shortBand` shows the band's one word where its whole line would not fit.
    private func lockHero(_ night:Night,numeral:Font.TextStyle,accessBesideScore:Bool=false,second:Bool=true,shortBand:Bool=false,note:Bool=false)->some View {
        VStack(alignment:.leading,spacing:0) {
            // Serif, as the park's name is on every other face.
            Text(night.park.shortName).font(.system(.headline,design:.serif)).lineLimit(1)
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text("\(night.score.value)").scoreNumeral(numeral,accent:accent).widgetAccentable().overSky().modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                if accessBesideScore { accessLines(.caption,limit:1,wrap:false) }
                else if shortBand { Text(night.faceShortBand).font(.caption).lineLimit(1).minimumScaleFactor(0.8) }
                // Unlimited here, so a band that needs a third line does not fit and the short word is chosen.
                else { Text(night.faceBand).font(.caption).fixedSize(horizontal:false,vertical:true) }
            }
            accessLines(.caption,from:accessBesideScore ? 1 : 0,limit:second ? 2 : 1,wrap:false)
            if note { noteLines(night,.caption,limit:1,beside:false) }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    /// `access` puts that many lines about getting in where the eyebrow was (the small widget), the first on
    /// up to two lines with `wrap`; the medium widget shows them below instead. The Moon rides the widget's top trailing
    /// corner on the small widget; on the medium one, whose corner belongs to the week, it sits just
    /// after the eyebrow, never floating mid-row at the edge of a narrow column.
    private func homeContent(_ night:Night,access:Int=0,wrap:Bool=false,second:Bool?=nil,notes:Int=0,basis:Bool=true)->some View {
        let pinned=family == .systemSmall, mark=access>0 && !entry.access.isEmpty
        return VStack(alignment:.leading,spacing:4) {
            if !typeSize.isAccessibilitySize {
                if pinned, !wrap, entry.access.first == .closesAtNight, mark {
                    // On one line, "Park closes at night" is never shrunk to keep the Moon beside it: its short form
                    // stands there, and where even that does not fit the Moon goes.
                    ViewThatFits(in:.horizontal) {
                        ForEach([AccessLine.closesAtNight.text,closingShort],id:\.self) { words in
                            HStack(alignment:.center,spacing:6) {
                                Label { Text(words).foregroundStyle(ink).lineLimit(1) } icon:{ accessSign(.closesAtNight) }.font(.caption2.weight(.medium)).widgetAccentable().overSky()
                                Spacer(minLength:4)
                                moon(night).frame(width:18,height:18).overSky().id(night.id)
                            }
                        }
                        accessLabel(.closesAtNight,.caption2,lines:1)
                    }
                } else {
                    HStack(alignment:.center,spacing:6) {
                        // A closure here takes the lines it needs, so a layout that would cut it does not fit: the
                        // layouts further on keep it whole.
                        if mark, let line=entry.access.first { accessLabel(line,.caption2,lines:Self.whole(line) ? 9 : wrap ? 2 : 1) }
                        else { nightEyebrow(night) }
                        if pinned { Spacer(minLength:4) }
                        moon(night).frame(width:18,height:18).overSky().id(night.id)
                        if !pinned { Spacer(minLength:0) }
                    }
                }
                // The second, across the whole width.
                if mark { accessLines(.caption2,from:1,limit:access,second:second ?? wrap) }
            } else if mark { accessLines(.caption2,limit:access,wrap:wrap,second:second ?? wrap) }
            // The band word straight under the numeral, as on the dial.
            VStack(alignment:.leading,spacing:0) {
                Text("\(night.score.value)").scoreNumeral(size:48,accent:accent).widgetAccentable().overSky()
                    .modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                band(night,.subheadline)
            }
            placeName(night,.caption)
            if basis { basisNote(night,.caption2) }
            if notes>0 { noteLines(night,.caption2,limit:notes) }
        }.frame(maxWidth:.infinity,alignment:.leading)
        // While a night button's tap is being answered, the system marks what is about to change.
        .invalidatableContent(entry.stepScope != nil)
    }
    /// The medium widget at accessibility sizes: the score and its band at the leading edge, and beside them the lines about
    /// getting in, each whole (a layout that would cut one does not fit), the place's name, what the score rests on and
    /// `notes` of the notes; `tight`, the band and the name a step smaller.
    private func besideContent(_ night:Night,notes:Int=0,basis:Bool=true,tight:Bool=false)->some View {
        HStack(alignment:.top,spacing:14) {
            VStack(alignment:.leading,spacing:0) {
                Text("\(night.score.value)").scoreNumeral(size:48,accent:accent).widgetAccentable().overSky()
                    .modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                band(night,tight ? .footnote : .subheadline)
            }.fixedSize()
            VStack(alignment:.leading,spacing:tight ? 2 : 4) {
                accessLines(.caption2,wrap:true,second:true,whole:true)
                // No word of the name or the basis broken inside: such a layout does not fit (`WholeWords`).
                placeName(night,tight ? .caption2 : .caption,whole:true)
                if basis { basisNote(night,.caption2,whole:true) }
                if notes>0 { noteLines(night,.caption2,limit:notes) }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,alignment:.leading)
        .invalidatableContent(entry.stepScope != nil)
    }
    /// The medium widget at accessibility sizes, short of height beside the score: the lines about getting in across the
    /// whole width, each whole, and under them the score with its band and the place's name beside it.
    private func acrossContent(_ night:Night,tight:Bool=false)->some View {
        VStack(alignment:.leading,spacing:2) {
            accessLines(.caption2,wrap:true,second:true,whole:true)
            HStack(alignment:.center,spacing:12) {
                Text("\(night.score.value)").scoreNumeral(size:tight ? 40 : 48,accent:accent).widgetAccentable().overSky()
                    .modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion)).fixedSize()
                VStack(alignment:.leading,spacing:0) {
                    band(night,tight ? .footnote : .subheadline,whole:true)
                    placeName(night,.caption2,whole:true)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
        .invalidatableContent(entry.stepScope != nil)
    }
    /// "Tonight's sky", or the night the buttons moved to ("Sat, Oct 17"), always in words.
    private func nightEyebrow(_ night:Night)->some View {
        Group {
            if isTonight(night) { eyebrow("Tonight's sky") }
            else { eyebrow(Text(verbatim:night.park.dayLabel(night.id))) }
        }.modifier(NightTurn(reduceMotion:reduceMotion))
    }
    private func isTonight(_ night:Night)->Bool { entry.night.map { $0.id == night.id } ?? true }
    /// Previous and next night (medium and large, `WidgetNightStep`): a pair of chevrons in one
    /// capsule, as the "2 of 3" button is drawn. Tonight has no previous night and the week's last
    /// night no next one: that chevron is dimmed and is not a button, and VoiceOver skips it.
    @ViewBuilder private func nightStepper(_ shown:Night)->some View {
        if let scope=entry.stepScope, let tonight=entry.night, entry.week.count>1 {
            let last=entry.week.count-1
            HStack(spacing:0) {
                stepButton(scope:scope,tonight:tonight,shown:shown,to:entry.offset-1,enabled:entry.offset>0,symbol:"chevron.backward",label:"Previous night")
                stepButton(scope:scope,tonight:tonight,shown:shown,to:entry.offset+1,enabled:entry.offset<last,symbol:"chevron.forward",label:"Next night")
            }
            .background(ink.opacity(tinted ? 0.22 : 0.13),in:Capsule())
            .overSky()
            .dynamicTypeSize(.small ... .large)
        }
    }
    /// Each chevron draws 36 by 28 inside the capsule, and its tap target is 44 by 44: 8 pt more on
    /// the capsule's outer side (the two targets meet at its middle, never overlapping), 12 above
    /// (the widget's top margin) and 4 below (short of the week's initials). Transparent padding,
    /// taken back by negative padding, so the capsule and the layout around it keep their size.
    @ViewBuilder private func stepButton(scope:String,tonight:Night,shown:Night,to offset:Int,enabled:Bool,symbol:String,label:LocalizedStringKey)->some View {
        let glyph=Image(systemName:symbol).font(.caption.weight(.semibold)).frame(width:36,height:28)
        let outer:Edge.Set=offset<entry.offset ? .leading : .trailing
        if enabled {
            Button(intent:StepWidgetNightIntent(scope:scope,park:tonight.park.id,tonight:tonight.id,offset:offset)) {
                glyph.foregroundStyle(ink)
                    .padding(outer,StepTarget.side).padding(.top,StepTarget.above).padding(.bottom,StepTarget.below)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.plain)
                .padding(outer,-StepTarget.side).padding(.top,-StepTarget.above).padding(.bottom,-StepTarget.below)
                .accessibilityLabel(label)
                // Where the widget is now, since the face's own summary is a separate element.
                .accessibilityValue(isTonight(shown) ? Text("Tonight") : Text(verbatim:shown.park.dayLabel(shown.id)))
        } else {
            glyph.foregroundStyle(ink.opacity(0.3)).accessibilityHidden(true)
        }
    }
    /// The night buttons' transparent reach past each 36 by 28 chevron, to a 44 by 44 target.
    private enum StepTarget {
        static let side:CGFloat=8, above:CGFloat=12, below:CGFloat=4
    }
    @ViewBuilder private func moon(_ night:Night)->some View {
        WidgetMoon(phase:night.sky.moon,southern:night.park.latitude<0,park:night.park.id,night:night.id,side:34,palette:palette)
            .modifier(NightVisionFilter(enabled:nightVision,red:look.red))
    }
    /// Seven nights as small skies, as the app's week strip draws them: the dot grows with the score
    /// across the week's own range, the best night gets a ring (none when every night scores alike,
    /// `WeekBest.ringed`), early looks are half-filled and nights without a cloud forecast hollow.
    /// The medium widget's right column: the week, then under it the lines about getting in and, with no alert, the notes.
    private func weekColumn(_ shown:Night,tight:Bool,scores:Bool=true,second:Bool=false,whole:Bool=false)->some View {
        VStack(alignment:.leading,spacing:tight ? 4 : 8) {
            weekStrip(entry.week,tight:tight,scores:scores)
            VStack(alignment:.leading,spacing:2) {
                accessLines(.caption2,second:second,whole:whole)
                if entry.shownDanger == nil { noteLines(shown,.caption2,limit:2-min(1,entry.access.count)) }
            }.accessibilityHidden(true)
        }
    }
    private func weekStrip(_ week:[Night],tight:Bool=false,scores:Bool=true)->some View {
        let best=WeekBest.ringed(week)?.id
        let (low,high)=NightMark.range(week)
        return VStack(alignment:.leading,spacing:tight ? 3 : 6) {
            HStack(spacing:0) {
                // With night buttons, they lead the row and the week's columns say the rest.
                if entry.stepScope != nil, let night=entry.shown { nightStepper(night) }
                else { eyebrow("Next 7 nights").accessibilityHidden(true) }
                // Room for the "2 of 3" button laid over the top corner.
                Spacer(minLength:entry.savedCount>1 ? 62 : 0)
            }.frame(minHeight:entry.savedCount>1 ? 24 : nil)
            HStack(spacing:0) {
                ForEach(week) { night in
                    VStack(spacing:tight ? 2 : 5) {
                        Text(night.park.weekdayInitial(night.id)).font(.caption2.weight(night.id==best ? .bold : .regular)).foregroundStyle(night.id==best || entry.marks(night) ? ink : muted)
                        ZStack {
                            if night.id==best { Circle().stroke(accent.opacity(0.8),lineWidth:0.8*palette.stroke).frame(width:22,height:22) }
                            // 8 pt at most, so the 11 pt ring stays just outside the largest dot, as in the app.
                            let d=2*NightMark.drawnRadius(NightMark.radius(score:night.score.value,low:low,high:high,largest:8),fill:night.basis.fill,lineWidth:1,stroke:palette.stroke)
                            NightDot(fill:night.basis.fill,color:accent,fillOpacity:palette.markOpacity(score:night.score.value),lineWidth:palette.stroke,mark:NightMark.mark(night,differentiate:differentiate)).frame(width:d,height:d).widgetAccentable()
                        }.frame(height:tight ? 22 : 24)
                        if scores { Text("\(night.score.value)").font(.caption2.monospacedDigit()).foregroundStyle(entry.marks(night) ? ink : muted).lineLimit(1).minimumScaleFactor(0.8) }
                    }.frame(maxWidth:.infinity)
                    // The night on the face, where the buttons can move it.
                    .background { if entry.marks(night) { RoundedRectangle(cornerRadius:8).fill(ink.opacity(tinted ? 0.2 : 0.12)) } }
                }
            }.accessibilityHidden(true).overSky()
            // A line about getting in takes this line's room below; the ring already marks the best night.
            if !tight, entry.access.isEmpty, let line=WeekBest.label(week) {
                // Whole where it fits, else its short form ("Meilleure de la semaine : ven. · 85" was cut before its score).
                ViewThatFits(in:.horizontal) {
                    Text(line).lineLimit(1)
                    Text(WeekBest.short(week) ?? line).lineLimit(1).minimumScaleFactor(0.8)
                }.font(.caption2).foregroundStyle(ink).accessibilityHidden(true).overSky()
            }
        }.dynamicTypeSize(...DynamicTypeSize.large) // Seven fixed columns: 11 pt text that always fits.
    }
    /// The small widget with "Closures not checked", in the order of what gives way to it (`uncheckedLeads`).
    @ViewBuilder private func notedContent(_ night:Night)->some View {
        if uncheckedLeads && !uncheckedGivesWay {
            Group {
                compactContent(night,note:true,size:48)
                compactContent(night,note:true)
                compactContent(night,note:true,size:34)
                compactContent(night,note:true,shortBasis:true)
                compactContent(night,note:true,shortBasis:true,size:34)
                compactContent(night,basis:false,note:true,size:34)
            }.dynamicTypeSize(.small ... .xxxLarge)
        }
    }
    /// What the score rests on, under the band. The whole of it in as many lines as it needs where it names a reason to
    /// act on ("No recent forecast") or smoke; `short`, or where one line is too narrow, in a word or two (`faceShortBasis`).
    @ViewBuilder private func compactBasis(_ night:Night,short:Bool)->some View {
        if let line=night.faceBasis(entry.notes).line {
            let brief=night.faceShortBasis ?? line
            Group {
                if short { Text(brief).fixedSize(horizontal:false,vertical:true) }
                else if night.cloudReason(entry.notes) != nil || night.smokeLabel != nil { Text(line).fixedSize(horizontal:false,vertical:true) }
                else { ViewThatFits(in:.horizontal) { Text(line).lineLimit(1); Text(brief).lineLimit(1) } }
            }.font(.caption2).foregroundStyle(muted).overSky()
        }
    }
    /// `note` keeps the first note, under the basis on one line: its one word ("Estimate") where the whole is longer.
    /// `wrap` gives a line about getting in up to two lines. `shortBasis`: see `compactBasis`.
    private func compactContent(_ night:Night,access:Int=1,wrap:Bool=false,basis:Bool=true,note:Bool=false,shortBasis:Bool=false,whole:Bool=false,size:CGFloat=40)->some View {
        VStack(alignment:.leading,spacing:size<40 ? 2 : 4) {
            accessLines(.caption2,limit:access,wrap:wrap,second:wrap,whole:whole)
            // In the accent group as on every other face, so a tinted Home Screen keeps the score its hero.
            VStack(alignment:.leading,spacing:0) {
                Text("\(night.score.value)").scoreNumeral(size:size,accent:accent).widgetAccentable().overSky().modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                band(night,.footnote)
            }
            placeName(night,.caption2)
            if note {
                VStack(alignment:.leading,spacing:1) {
                    if basis { compactBasis(night,short:shortBasis) }
                    noteLines(night,.caption2,limit:1)
                }
            } else if basis, shortBasis { compactBasis(night,short:true) } else if basis { basisNote(night,.caption2) }
        }.frame(maxWidth:.infinity,alignment:.leading)
        // The Moon keeps its corner where no line about getting in stands there.
        .overlay(alignment:.topTrailing) { if note && entry.access.isEmpty && family == .systemSmall { moon(night).frame(width:18,height:18).overSky() } }
    }
    /// The large widget: tonight at the shown park, then its coming nights as a calendar of small
    /// skies (the same marks as the app's calendar: size for score, hollow without a forecast, a
    /// ring on the best, a glyph on shower peaks and eclipses).
    /// Its gaps close up before anything leaves the widget's margins (`largeGap`); on the smallest iPhone's large
    /// widget the rows of the month close up too, and the best night's line goes, since the ring marks that night.
    private func largeContent(_ night:Night,month:NightPlanner.Month)->some View {
        ViewThatFits(in:.vertical) {
            // A closure or danger alert whole, in as many lines as it needs, before one cut or set smaller (`accessWords`).
            if alerted {
                largeContent(night,month:month,tight:false,whole:true)
                largeContent(night,month:month,tight:true,whole:true)
            }
            largeContent(night,month:month,tight:false)
            largeContent(night,month:month,tight:true)
        }.dynamicTypeSize(.small ... .xLarge)
    }
    /// A closure or danger alert is among the face's lines about getting in.
    private var alerted:Bool { entry.access.contains { $0 != .closesAtNight } }
    /// No night is called the best at a park that closes every night, drawn or spoken: under "Park closes at night",
    /// "Best: tonight" reads as an invitation. The ring stays (DECISIONS 2026-12-21).
    private var closesAtNight:Bool { entry.access.contains(.closesAtNight) }
    private var largeGap:some View { Color.clear.frame(width:1).frame(minHeight:3,idealHeight:3,maxHeight:10) }
    private func largeContent(_ night:Night,month:NightPlanner.Month,tight:Bool,whole:Bool=false)->some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:0) {
                // The lines about getting in take the eyebrow's place, so the month keeps its room. On another
                // night the night's date leads, and the first of them takes the best night's line below
                // (all of them are in the spoken summary, and back on tonight's face).
                Group {
                    if !isTonight(night) { largeEyebrow(Text(verbatim:night.park.dayLabel(night.id))) }
                    else if !entry.access.isEmpty { accessLines(.caption2,second:whole,whole:whole) }
                    else { largeEyebrow(Text("Tonight's sky")) }
                }.accessibilityHidden(true)
                Spacer(minLength:6)
                nightStepper(night)
                // Room for the "2 of 3" button laid over the top corner.
                if entry.savedCount>1 { Color.clear.frame(width:entry.stepScope == nil ? 64 : 78,height:1) }
            }.frame(minHeight:entry.savedCount>1 ? 24 : nil)
            largeGap
            VStack(alignment:.leading,spacing:0) {
                VStack(alignment:.leading,spacing:2) {
                    HStack(alignment:.center,spacing:12) {
                        VStack(alignment:.leading,spacing:0) {
                            // The longest park names on the narrowest faces: never under 11 pt ("Great Smoky Mountains" was cut).
                            Text(night.park.shortName).font(.system(.headline,design:.serif)).lineLimit(1).minimumScaleFactor(typeSize < .large ? 0.75 : 0.65).overSky()
                            HStack(alignment:.firstTextBaseline,spacing:8) {
                                Text("\(night.score.value)").scoreNumeral(size:44,accent:accent).widgetAccentable().overSky()
                                    .modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                                band(night,.subheadline)
                            }
                        }.layoutPriority(1)
                        Spacer(minLength:4)
                        VStack(alignment:.trailing,spacing:3) {
                            // A name on two lines takes its second from the disc, so the row stays as tall.
                            let name=moonName(night), side=name.contains("\n") ? 24.0 : 34
                            moon(night).frame(width:side,height:side).overSky().id(night.id)
                            Text(name).font(.caption2).multilineTextAlignment(.trailing).fixedSize().overSky()
                            Text(night.sky.moon.litText).font(.caption2).foregroundStyle(muted).overSky()
                        }.fixedSize(horizontal:true,vertical:false)
                    }
                    // Across the whole width, under the score and the Moon: beside the score "Prévision de nuages
                    // indisponible" took three lines and pushed the month out of the margins.
                    basisNote(night,.caption,keyed:keysHollow(night,month))
                }.invalidatableContent(entry.stepScope != nil)
                largeGap
                monthGrid(night.park,month:month,gap:tight ? 1 : 4,shown:entry.marks(night) ? night.id : nil)
                let best=tight || closesAtNight ? nil : month.best, shower=tight ? nil : entry.shower, hollow=hollowKey(month,night:night), noted = !isTonight(night) && !entry.access.isEmpty || !sharedNotes(night).isEmpty
                if best != nil || shower != nil || hollow != nil || noted {
                    largeGap
                    HStack(spacing:6) {
                        // The ring already marks the best night; a line about getting in that the header cannot hold
                        // takes its place, and so does a note (`FaceNote`).
                        if !isTonight(night), !entry.access.isEmpty { accessLines(.caption2,limit:1,wrap:whole,whole:whole) }
                        else if !sharedNotes(night).isEmpty { sharedNoteLine(night) }
                        // In the next meteor shower's peak week, its place and rate take the best night's line (the ring still marks
                        // that night): whole where it fits, else its short form, which keeps the place and the night.
                        else if let shower {
                            ViewThatFits(in:.horizontal) {
                                Text(shower.sentence).lineLimit(1)
                                Text(shower.shortSentence).lineLimit(1).minimumScaleFactor(0.8)
                            }.font(.caption2).overSky()
                        }
                        else if let best, let top=month.nights.compactMap({ $0 }).first(where:{ $0.id==best }) {
                            Text(Self.bestLine(top,shown:night,tonightShown:isTonight(night))).font(.caption2).lineLimit(1).minimumScaleFactor(0.8).overSky()
                        }
                        Spacer(minLength:4)
                        if let hollow {
                            Circle().stroke(accent,lineWidth:palette.stroke).frame(width:6,height:6)
                            Text(hollow).font(.caption2).foregroundStyle(muted).lineLimit(1).overSky()
                        }
                    }
                }
            }.summarized(summary(night))
        }
    }
    /// The Moon's name on two lines where it and the park's are both long ("Gibbeuse décroissante" beside "Great Smoky Mountains"):
    /// the column keeps its width, so the park's name was the one cut.
    private func moonName(_ night:Night)->String {
        let name=night.sky.moon.name
        guard name.count+night.park.shortName.count>36, let space=name.lastIndex(of:" ") else { return name }
        return name[..<space]+"\n"+name[name.index(after:space)...]
    }
    private func largeEyebrow(_ text:Text)->some View {
        text.textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.medium)).tracking(Lettering.spaced ? 1.2 : 0).foregroundStyle(muted)
            .lineLimit(1).minimumScaleFactor(0.8).accessibilityHidden(true).modifier(NightTurn(reduceMotion:reduceMotion)).overSky()
    }
    /// iPad's extra-large widget: tonight on the left, large enough to read across a room, and the
    /// coming nights as the same calendar of small skies on the right.
    private func extraLargeContent(_ night:Night,month:NightPlanner.Month)->some View {
        // Short of height (273 pt inside on the smaller iPads), the month's best goes first, since the ring marks that night, then
        // the Moon's row, both still spoken; then some of the score's size; then the larger text; only then is a closure cut.
        ViewThatFits(in:.vertical) {
            if alerted {
                ForEach([2,1,0,-1],id:\.self) { extraLargeContent(night,month:month,whole:true,extras:$0) }
                extraLargeContent(night,month:month,whole:true,extras:-1).dynamicTypeSize(.small ... .large)
            }
            ForEach([12,11,10],id:\.self) { extraLargeContent(night,month:month,whole:false,extras:$0-10) }
            extraLargeContent(night,month:month,whole:false,extras:0).dynamicTypeSize(.small ... .large)
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    /// `extras`: 2 draws the Moon's row and the month's best, 1 the Moon's row alone, 0 neither; -1 closes up too, with a smaller score.
    private func extraLargeContent(_ night:Night,month:NightPlanner.Month,whole:Bool,extras:Int)->some View {
        HStack(alignment:.top,spacing:28) {
            VStack(alignment:.leading,spacing:extras<0 ? 3 : 8) {
                Text("Tonight's sky").textCase(Lettering.spaced ? .uppercase : nil).font(.caption.weight(.medium)).tracking(Lettering.spaced ? 1.4 : 0).foregroundStyle(muted).overSky()
                WholeWords(night.park.shortName,refuses:false) { $0.font(.system(.title3,design:.serif)) }.lineLimit(2).minimumScaleFactor(0.8).overSky()
                Text("\(night.score.value)").scoreNumeral(size:extras<0 ? 56 : 72,accent:accent).widgetAccentable().overSky().modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                // What the clouds rest on is never larger than the closure or danger alert under it.
                VStack(alignment:.leading,spacing:0) { band(night,.title3); basisNote(night,alerted ? .caption : .subheadline,keyed:keysHollow(night,month)) }
                // Directly under the score, before the Moon and the month's best, as the spoken summary says it.
                accessLines(.caption,second:whole,whole:whole).padding(.top,4)
                noteLines(night,.caption).padding(.top,4)
                if extras>0 {
                    HStack(alignment:.center,spacing:10) {
                        moon(night).frame(width:34,height:34).overSky()
                        VStack(alignment:.leading,spacing:2) {
                            Text(night.sky.moon.name).font(.caption).overSky()
                            Text(night.sky.moon.litText).font(.caption2).foregroundStyle(muted).overSky()
                        }
                    }.padding(.top,10)
                }
                if extras>1, !closesAtNight, let best=month.best, let top=month.nights.compactMap({ $0 }).first(where:{ $0.id==best }) {
                    Text(Self.bestLine(top,shown:night,tonightShown:isTonight(night))).font(.caption).lineLimit(1).minimumScaleFactor(0.8).overSky()
                }
            }.frame(width:200,alignment:.leading)
            VStack(alignment:.leading,spacing:8) {
                // Room for the "2 of 3" button laid over the top corner.
                Color.clear.frame(height:entry.savedCount>1 ? 18 : 0)
                monthGrid(night.park,month:month)
                if let hollow=hollowKey(month,night:night) {
                    HStack(spacing:6) { Circle().stroke(accent,lineWidth:palette.stroke).frame(width:6,height:6); Text(hollow).font(.caption2).foregroundStyle(muted).overSky() }
                }
            }
        }.dynamicTypeSize(.small ... .xLarge)
    }
    /// iPad's portrait extra-large widget (iOS 27): tonight above, large enough to read across a
    /// room, then the coming nights as the calendar of small skies, then what the marks mean.
    private func portraitContent(_ night:Night,month:NightPlanner.Month)->some View {
        ViewThatFits(in:.vertical) {
            if alerted { portraitContent(night,month:month,whole:true) }
            portraitContent(night,month:month,whole:false)
        }
    }
    private func portraitContent(_ night:Night,month:NightPlanner.Month,whole:Bool)->some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:0) {
                Text("Tonight's sky").textCase(Lettering.spaced ? .uppercase : nil).font(.caption.weight(.medium)).tracking(Lettering.spaced ? 1.4 : 0).foregroundStyle(muted).overSky()
                Spacer(minLength:entry.savedCount>1 ? 70 : 0)
            }.frame(minHeight:entry.savedCount>1 ? 24 : nil)
            HStack(alignment:.center,spacing:16) {
                VStack(alignment:.leading,spacing:2) {
                    WholeWords(night.park.shortName,refuses:false) { $0.font(.system(.title2,design:.serif)) }.lineLimit(2).minimumScaleFactor(0.8).overSky()
                    HStack(alignment:.firstTextBaseline,spacing:10) {
                        Text("\(night.score.value)").scoreNumeral(size:80,accent:accent).widgetAccentable().overSky().modifier(NightTurn(value:night.score.value,reduceMotion:reduceMotion))
                        bandBeside(night,.title3,note:.subheadline,keyed:keysHollow(night,month))
                    }
                }
                Spacer(minLength:8)
                VStack(alignment:.center,spacing:4) {
                    moon(night).frame(width:56,height:56).overSky()
                    Text(night.sky.moon.name).font(.caption).overSky()
                    Text(night.sky.moon.litText).font(.caption2).foregroundStyle(muted).overSky()
                }
            }
            accessLines(.subheadline,second:whole,whole:whole)
            noteLines(night,.subheadline)
            Spacer(minLength:0)
            monthGrid(night.park,month:month,scale:1.4)
            Spacer(minLength:0)
            HStack(spacing:6) {
                if !closesAtNight, let best=month.best, let top=month.nights.compactMap({ $0 }).first(where:{ $0.id==best }) {
                    Text(Self.bestLine(top,shown:night,tonightShown:isTonight(night))).font(.caption).lineLimit(1).minimumScaleFactor(0.8).overSky()
                }
                Spacer(minLength:4)
                if let hollow=hollowKey(month,night:night) {
                    Circle().stroke(accent,lineWidth:palette.stroke).frame(width:6,height:6)
                    Text(hollow).font(.caption2).foregroundStyle(muted).lineLimit(1).overSky()
                }
            }
        }.dynamicTypeSize(.small ... .xLarge)
    }
    /// `scale` enlarges the cells, rings and dots together (the portrait extra-large widget).
    /// `shown` marks the night on the face, where night buttons can move it. `gap`: between its rows.
    private func monthGrid(_ park:Park,month:NightPlanner.Month,scale:Double=1,gap:Double=4,shown:Date?=nil)->some View {
        let rows=stride(from:0,to:month.nights.count,by:7).map { Array(month.nights[$0..<min($0+7,month.nights.count)]) }
        let first=month.tonight?.id
        return Grid(horizontalSpacing:0,verticalSpacing:gap*scale) {
            GridRow {
                ForEach(0..<7,id:\.self) { column in
                    Text(weekdayInitial(park,month:month,column:column)).font((scale>1 ? Font.caption : .caption2).weight(.medium)).foregroundStyle(muted).frame(maxWidth:.infinity)
                }
            }
            ForEach(Array(rows.enumerated()),id:\.offset) { _,row in
                GridRow {
                    ForEach(Array(row.enumerated()),id:\.offset) { _,night in
                        if let night { nightCell(night,best:night.id==month.best,tonight:night.id==first,event:month.events[night.id],scale:scale,shown:night.id==shown) }
                        else { Color.clear.frame(height:28*scale) }
                    }
                }
            }
        }.overSky().dynamicTypeSize(...DynamicTypeSize.large) // Fixed 28 pt cells: 11 pt numerals, never clipped.
    }
    private func weekdayInitial(_ park:Park,month:NightPlanner.Month,column:Int)->String {
        let lead=month.nights.prefix { $0 == nil }.count
        guard let tonight=month.tonight else { return "" }
        return park.weekdayInitial(park.date(tonight.id,addingDays:column-lead))
    }
    private func nightCell(_ night:Night,best:Bool,tonight:Bool,event:WhatsUp.Events.Glyph?,scale:Double=1,shown:Bool=false)->some View {
        let d=(4+9*Double(night.score.value)/100)*scale
        return VStack(spacing:0) {
            Text(night.park.calendar.component(.day,from:night.id),format:.number).font((scale>1 ? Font.caption : .caption2).weight(tonight ? .bold : .regular)).monospacedDigit()
                .foregroundStyle(tonight || shown ? ink : muted)
            ZStack {
                if best { Circle().stroke(accent.opacity(0.85),lineWidth:0.9*palette.stroke).frame(width:17*scale,height:17*scale) }
                NightDot(fill:night.basis.fill,color:accent.opacity(night.basis.fill == .full ? 1 : 0.85),fillOpacity:palette.markOpacity(score:night.score.value),lineWidth:0.9*palette.stroke,mark:NightMark.mark(night,differentiate:differentiate)).frame(width:d,height:d).widgetAccentable()
                // Beside the dot, never on it: the dot's size is the score and must stay readable.
                if let event { SkyGlyph(event == .eclipse ? .eclipse : .meteors,color:ink).frame(width:12*scale,height:12*scale).offset(x:13*scale,y:-3*scale) }
                // The best night's ring fits here; the cell stays 28 pt and spills into the row gap, so the month keeps its height.
            }.frame(height:17*scale)
        }.frame(maxWidth:.infinity).frame(height:28*scale)
            .background { if shown { RoundedRectangle(cornerRadius:6).fill(ink.opacity(tinted ? 0.2 : 0.12)).padding(.horizontal,2) } }
    }
    private func summary(_ night:Night)->String { Self.summary(night,entry:entry,family:family) }
    /// What VoiceOver says for the widget: the park, its score and band, then any closure in full
    /// in every family (the Lock Screen and the small widget show only its mark), right after the
    /// score it stands beside, as the watch says it; then what the score rests on, and what the
    /// larger families add.
    /// The month's best, spoken after the night's own score: when it is that night, it is named
    /// as tonight (or this night) rather than given the same score again.
    private static func bestSpoken(_ top:Night,shown:Night,ahead:Bool,count:Int)->String {
        guard top.id == shown.id else { return String(localized:"Best of the next \(count) nights: \(top.park.dayLabel(top.id)), darkness score \(top.score.value).") }
        // No count here, so the sentence needs no plural forms.
        return ahead ? String(localized:"This night is the best of the coming nights.") : String(localized:"Tonight is the best of the coming nights.")
    }
    static func summary(_ night:Night,entry:TonightEntry,family:WidgetFamily)->String {
        // Another night of the week, moved to with the night buttons: its date, then its Moon.
        let ahead=entry.night.map { $0.id != night.id } ?? false
        // The watch's complications say the same words (`Night.widgetSummary`).
        var tonight=night.widgetSummary(closure:entry.closure,danger:entry.shownDanger,ahead:ahead,reasonFollows:night.cloudReason(entry.notes) != nil)
        // What the face's notes say, right after the score and any closure, in every family; a danger
        // alert is already in the night's own words.
        let notes=entry.notes.filter(\.spokenAfterSummary).map { $0.spoken(wrist:false) }
        if !notes.isEmpty { tonight=Sentences.join([tonight]+notes) }
        var portraitXL=false
        if #available(iOS 27.0,*) { portraitXL = family == .systemExtraLargePortrait }
        if family == .systemLarge || family == .systemExtraLarge || portraitXL, let month=entry.month, let best=month.best, let top=month.nights.compactMap({ $0 }).first(where:{ $0.id==best }) {
            let count=month.nights.compactMap { $0 }.count
            // The large widget's shower line, said whole where the face shows it, in place of the month's best and of the same
            // peak's mark in the month; among the saved places, unless the widget is set to one.
            let shower=family == .systemLarge ? entry.shower : nil
            let showerPeak=shower.map { WhatsUp.peakNight($0.shower.peak,calendar:night.park.calendar) }
            let events=month.nights.compactMap { $0 }.filter { month.events[$0.id] != nil && !(month.events[$0.id] != .eclipse && $0.id == showerPeak) }
                .map { night in String(localized:"\(month.events[night.id] == .eclipse ? String(localized:"Lunar eclipse") : String(localized:"Meteor shower peak")), \(night.park.dayLabel(night.id))") }
            // Each event closed here: a day that ends in "Okt." takes no second period. Then the coming week's scores, short.
            let lead=shower.map { Sentences.join([Sentences.end($0.spokenSentence),entry.savedCount>0 ? Sentences.end(ShowerPlan.amongSaved) : ""]) } ?? (night.park.closesAtNight ? "" : bestSpoken(top,shown:night,ahead:ahead,count:count))
            return Sentences.join([tonight,Sentences.end(night.sky.moon.spoken),lead]+events.map(Sentences.end)+[weekSpoken(entry.week)].compactMap { $0 })
        }
        if ahead { tonight=Sentences.join([tonight,Sentences.end(night.sky.moon.spoken)]) }
        // The week's best as the strip shows it (`WeekBest`), "every night" included, then each of its nights.
        // At a park that closes every night no night is called the best, as on the face (`closesAtNight`).
        guard family == .systemMedium,let week=WeekBest.label(entry.week) else { return tonight }
        return Sentences.join([tonight,night.park.closesAtNight ? "" : Sentences.end(week)]+[weekSpoken(entry.week)].compactMap { $0 })
    }
    /// The week's nights as the strip draws them, each day with its score, in one short sentence: "Next 7 nights:
    /// tonight 62, Saturday 70, Sunday 81, …". A day's name stands before every score, so no two numbers are read
    /// back to back. Nil unless there are seven, which the words say.
    static func weekSpoken(_ week:[Night])->String? {
        guard week.count == 7, let first=week.first else { return nil }
        let days=week.map { night in
            let day=night.id == first.id ? String(localized:"tonight") : night.id.formatted(night.park.nightStyle().weekday(.wide))
            return String(localized:"\(day) \(night.score.value)")
        }
        return Sentences.end(String(localized:"\(String(localized:"Next 7 nights")): \(days.formatted(.list(type:.and)))"))
    }
}
private extension View {
    /// One spoken summary for the widget's information; a button beside it stays its own element.
    func summarized(_ label:String)->some View { accessibilityElement(children:.ignore).accessibilityLabel(label) }
}
/// How a night's words and score change when the night buttons move the face: the numeral rolls
/// to the new score, the words cross-fade; under Reduce Motion everything cross-fades in place.
struct NightTurn:ViewModifier {
    var value:Int?=nil
    let reduceMotion:Bool
    func body(content:Content)->some View {
        if let value, !reduceMotion { content.contentTransition(.numericText(value:Double(value))) }
        else { content.contentTransition(.opacity) }
    }
}
/// A still, seeded sky behind the widget. Widgets render once per entry, so nothing animates.
/// The real sky shows what the app's sky shows for that night (`RealSky.Visibility`): by the Sun's
/// height at the moment drawn, only the brightest stars in a white night and none under the midnight
/// sun (Denali in June), and without the faint stars under Increase Contrast. Plain black behind:
/// no twilight lift, so the widget's text keeps its contrast in every rendering mode.
struct WidgetSky:View {
    /// How far the stars fade under a widget's words (`shadesSky`): to a tenth, a fifth at most where the shade's soft
    /// edge meets the words; how far past the words it reaches, and how soft that edge is.
    static let shade=0.9, shadeReach:CGFloat=7, shadeEdge:CGFloat=2
    /// The Lock Screen's families, which the system draws in one tint over no sky.
    static func accessory(_ family:WidgetFamily)->Bool { [.accessoryInline,.accessoryCircular,.accessoryRectangular].contains(family) }
    @Environment(\.colorSchemeContrast) private var contrast
    let seed:String
    let ink:Color
    /// When known, the real stars over that park that night; seeded dots otherwise.
    var night:Night?=nil
    /// Night vision: every star in `ink`, the red itself. No window filter reaches a widget, and a star's
    /// own tint keeps most of its white, blue or orange.
    var nightVision=false
    var body:some View {
        let highContrast=contrast == .increased
        Canvas { context,size in
            if let night {
                let sky=SkyProjection.shared.sky(for:night.park,night:night.id)
                let seen=RealSky.Visibility(sunAltitude:sky.sunAltitude,highContrast:highContrast,liftAllowed:false)
                for (stars,level) in [(sky.bright,seen.bright),(sky.middle,seen.middle),(sky.faint,seen.faint)] where level>0 {
                    for star in stars {
                        let p=SkyProjection.screen(star.position,size:CGSize(width:size.width,height:size.height*1.6))
                        let y=p.y-size.height*0.3
                        guard p.x>=0,p.x<=size.width,y>=0,y<=size.height else { continue }
                        let d=star.diameter*0.7
                        context.fill(Path(ellipseIn:CGRect(x:p.x-d/2,y:y-d/2,width:d,height:d)),with:.color((nightVision ? ink : star.tint(ink)).opacity(star.brightness*0.55*level)))
                    }
                }
                return
            }
            var generator=SeededGenerator(seed:seed)
            for _ in 0..<36 {
                let d=Double.random(in:0.6..<1.7,using:&generator)
                let rect=CGRect(x:Double.random(in:0..<size.width,using:&generator),y:Double.random(in:0..<size.height,using:&generator),width:d,height:d)
                context.fill(Path(ellipseIn:rect),with:.color(ink.opacity(Double.random(in:0.12..<0.45,using:&generator))))
            }
        }.background(Color.black)
    }
}
/// Where a widget's words stand over `WidgetSky`, so the stars under them fade (`shadesSky`).
struct OverSkyKey:PreferenceKey {
    static let defaultValue:[Anchor<CGRect>]=[]
    static func reduce(value:inout [Anchor<CGRect>],nextValue:()->[Anchor<CGRect>]) { value.append(contentsOf:nextValue()) }
}
extension View {
    /// Words, or the marks read with them, drawn over a widget's sky: a star just after a word reads as a full stop, so
    /// the stars under them fade (`shadesSky`).
    func overSky()->some View { anchorPreference(key:OverSkyKey.self,value:.bounds) { [$0] } }
    /// Under every `overSky` view the stars of `WidgetSky` fade to a tenth, with a soft edge, and stay whole everywhere
    /// else: black laid over the sky's black, in both palettes. Only where `on`: in full colour, where the system draws
    /// the sky; on a tinted face a dark shape would show.
    @ViewBuilder func shadesSky(_ on:Bool)->some View {
        if on {
            backgroundPreferenceValue(OverSkyKey.self) { anchors in
                GeometryReader { proxy in
                    Path { path in
                        for anchor in anchors {
                            path.addRoundedRect(in:proxy[anchor].insetBy(dx:-WidgetSky.shadeReach,dy:-WidgetSky.shadeReach),cornerSize:CGSize(width:WidgetSky.shadeReach,height:WidgetSky.shadeReach))
                        }
                    }.fill(Color.black.opacity(WidgetSky.shade)).blur(radius:WidgetSky.shadeEdge)
                }.accessibilityHidden(true).allowsHitTesting(false)
            }
        } else { self }
    }
}
#if DEBUG
struct WidgetReviewView:View {
    let entry:TonightEntry
    /// `widgets-large`: the large family in full colour, night vision and a tinted Home Screen.
    var large=false
    /// `widgets-xl`: iPad's extra-large family.
    var extraLarge=false
    private func card(_ family:WidgetFamily,_ entry:TonightEntry,height:Double,mode:WidgetRenderingMode = .fullColor)->some View {
        TonightWidgetView(previewFamily:family,entry:entry,shadesStars:true).environment(\.widgetRenderingMode,mode)
            .frame(maxWidth:family == .systemSmall ? 158 : .infinity).frame(height:height).padding(16)
            .background(mode == .fullColor ? AnyView(WidgetSky(seed:entry.night?.park.id ?? "nyx",ink:.white,night:entry.night)) : AnyView(Color.black))
            .clipShape(RoundedRectangle(cornerRadius:24))
    }
    /// StandBy at night draws a widget from its luminance in deep red, with no background.
    private func standBy<Content:View>(_ content:Content)->some View {
        content.saturation(0).colorMultiply(Color(red:1,green:0.16,blue:0.12)).background(Color.black)
    }
    /// `widgets-step`: the medium widget with its night buttons, on tonight, a night ahead and the
    /// last night, with a closure and in night vision; `widgets-step-large`: the large widget, a
    /// night ahead with a closure, tonight, and the last night on a tinted Home Screen.
    var stepped=false
    var steppedLarge=false
    private func steppedEntry(_ entry:TonightEntry,offset:Int,family:String,closure:String?=nil,nightVision:Bool=false)->TonightEntry {
        var moved=TonightEntry(date:entry.date,night:entry.night,nightVision:nightVision,week:entry.week,month:entry.month,
                               position:entry.position,savedCount:entry.savedCount,closure:closure)
        moved.stepScope=WidgetNightStep.scope(place:nil,family:family)
        moved.offset=offset
        return moved
    }
    /// `widgets-new`: the inline Lock Screen widget, the Moon widget, a closure line and a widget set to one park.
    var newer=false
    /// `widgets-xl-portrait`: iPad's portrait extra-large family (iOS 27), at an illustrative size.
    var portrait=false
    /// The Moon widget for the shown park.
    var moon:MoonEntry?=nil
    /// `widgets-notes`: the notes under the score (`FaceNote`): closures not checked, an old forecast
    /// (and with Cloud forecasts off), and Denali in June with no true darkness, in each family with room.
    var notes=false
    private func noted(unchecked:Bool=false,old:Bool=false,off:Bool=false,danger:String?=nil)->TonightEntry {
        var noted=entry; noted.closure=nil; noted.unchecked=unchecked; noted.cloudsOld=old; noted.forecastsOff=off; noted.danger=danger
        return noted
    }
    /// A danger alert's words, illustrative only.
    private let heat="Extreme heat. Carry water and avoid hiking after 10 a.m."
    /// Denali on a June night: no true darkness, and closures not checked.
    private var polar:TonightEntry? {
        guard let dena=(try? ParkData.load())?.first(where:{ $0.id == "dena" }),
              let june=dena.calendar.date(from:DateComponents(year:2026,month:6,day:20,hour:22)) else { return nil }
        var builder=TonightTimeline(snapshot:SavedSkySnapshot(parks:[dena],forecasts:[:]),large:true)
        return builder.entry(at:june)
    }
    /// White Sands tonight, which closes to the public every night: alone, and with a closure (illustrative words).
    private var gated:[TonightEntry]? {
        guard let whsa=(try? ParkData.load())?.first(where:{ $0.id == "whsa" }) else { return nil }
        return [nil,"Dunes Drive closed for missile testing"].map { closure in
            var builder=TonightTimeline(snapshot:SavedSkySnapshot(parks:[whsa],forecasts:[:],closures:closure.map { ["whsa":$0] } ?? [:]),large:true)
            return builder.entry(at:entry.date)
        }
    }
    private func with(_ entry:TonightEntry,closure:String?,pinned:Bool=false,nightVision:Bool?=nil)->TonightEntry {
        TonightEntry(date:entry.date,night:entry.night,nightVision:nightVision ?? entry.nightVision,week:entry.week,month:entry.month,
                     position:pinned ? 0 : entry.position,savedCount:pinned ? 0 : entry.savedCount,closure:closure)
    }
    private func moonCard(_ family:WidgetFamily,_ entry:MoonEntry,size:CGSize)->some View {
        MoonWidgetView(previewFamily:family,entry:entry,shadesStars:true).frame(width:size.width,height:size.height)
            .padding(family == .systemSmall ? 16 : 0)
            .background(family == .systemSmall ? AnyView(WidgetSky(seed:"moon",ink:.white)) : AnyView(Color.clear))
            .clipShape(RoundedRectangle(cornerRadius:family == .systemSmall ? 24 : 0))
    }
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            Text(verbatim:notes ? "Widget notes review" : stepped || steppedLarge ? "Night buttons review" : portrait ? "Portrait extra-large widget review" : newer ? "New widgets review" : extraLarge ? "Extra-large widget review" : large ? "Large widget review" : "Widget content review").font(.system(size:20,design:.serif))
            if notes {
                VStack(alignment:.leading,spacing:20) {
                Text(verbatim:"Closures not checked: small, medium, Lock Screen").font(.caption)
                card(.systemSmall,noted(unchecked:true),height:158)
                card(.systemMedium,noted(unchecked:true),height:158)
                TonightWidgetView(previewFamily:.accessoryRectangular,entry:noted(unchecked:true)).frame(width:160,height:72).foregroundStyle(.white)
                Text(verbatim:"A danger alert (illustrative words), with an old forecast: every family").font(.caption)
                card(.systemSmall,noted(old:true,danger:heat),height:158)
                card(.systemMedium,noted(old:true,danger:heat),height:158)
                card(.systemLarge,noted(old:true,danger:heat),height:338)
                HStack(spacing:12) {
                    TonightWidgetView(previewFamily:.accessoryCircular,entry:noted(danger:heat)).frame(width:68,height:68)
                    TonightWidgetView(previewFamily:.accessoryRectangular,entry:noted(old:true,danger:heat)).frame(width:160,height:72)
                }.foregroundStyle(.white)
                TonightWidgetView(previewFamily:.accessoryInline,entry:noted(danger:heat)).frame(height:22).foregroundStyle(.white)
                Text(verbatim:"An old forecast; Cloud forecasts off").font(.caption)
                card(.systemLarge,noted(old:true),height:338)
                card(.systemMedium,noted(old:true,off:true),height:158)
                Text(verbatim:"Closures not checked and an old forecast, sharing the line").font(.caption)
                card(.systemMedium,noted(unchecked:true,old:true),height:158)
                if let gated {
                    Text(verbatim:"White Sands closes every night: alone, closures not checked, then with a closure (illustrative words)").font(.caption)
                    ForEach([0,1],id:\.self) { i in
                        let shut=gated[i]
                        card(.systemSmall,shut,height:158)
                        card(.systemMedium,shut,height:158)
                        HStack(spacing:12) {
                            TonightWidgetView(previewFamily:.accessoryCircular,entry:shut).frame(width:68,height:68)
                            TonightWidgetView(previewFamily:.accessoryRectangular,entry:shut).frame(width:160,height:72)
                        }.foregroundStyle(.white)
                    }
                    card(.systemLarge,gated[1],height:338)
                    TonightWidgetView(previewFamily:.accessoryInline,entry:gated[0]).frame(height:22).foregroundStyle(.white)
                }
                if let polar {
                    Text(verbatim:"Denali in June: no true darkness, closures not checked").font(.caption)
                    card(.systemSmall,polar,height:158)
                    card(.systemMedium,polar,height:158)
                    card(.systemLarge,polar,height:338)
                    TonightWidgetView(previewFamily:.accessoryRectangular,entry:polar).frame(width:160,height:72).foregroundStyle(.white)
                    card(.systemExtraLarge,polar,height:330).frame(maxWidth:715+32)
                }
                }.ownType()
            } else if stepped {
                VStack(alignment:.leading,spacing:20) {
                let sample="Keys View Road closed at night"
                Text(verbatim:"Medium: tonight, three nights ahead, the last night").font(.caption)
                card(.systemMedium,steppedEntry(entry,offset:0,family:"medium"),height:158)
                card(.systemMedium,steppedEntry(entry,offset:3,family:"medium"),height:158)
                card(.systemMedium,steppedEntry(entry,offset:6,family:"medium"),height:158)
                Text(verbatim:"Medium with a closure; night vision").font(.caption)
                card(.systemMedium,steppedEntry(entry,offset:2,family:"medium",closure:sample),height:158)
                card(.systemMedium,steppedEntry(entry,offset:2,family:"medium",nightVision:true),height:158)
                }.ownType()
            } else if steppedLarge {
                VStack(alignment:.leading,spacing:20) {
                let sample="Keys View Road closed at night"
                Text(verbatim:"Large: a night ahead with a closure, tonight, tinted").font(.caption)
                card(.systemLarge,steppedEntry(entry,offset:4,family:"large",closure:sample),height:338)
                card(.systemLarge,steppedEntry(entry,offset:0,family:"large"),height:338)
                card(.systemLarge,steppedEntry(entry,offset:6,family:"large"),height:338,mode:.vibrant).saturation(0).colorMultiply(Color(white:0.85))
                }.ownType()
            } else if portrait {
                VStack(alignment:.leading,spacing:20) {
                if #available(iOS 27.0,*) {
                    card(.systemExtraLargePortrait,with(entry,closure:"Keys View Road closed at night"),height:740).frame(maxWidth:380+32)
                } else { Text(verbatim:"Portrait extra-large needs iOS 27.").font(.caption) }
                }.ownType()
            } else if newer {
                VStack(alignment:.leading,spacing:20) {
                let sample="Keys View Road closed at night"
                Text(verbatim:"Lock Screen: inline, Tonight and the Moon").font(.caption)
                HStack(spacing:24) {
                    TonightWidgetView(previewFamily:.accessoryInline,entry:entry).frame(height:22)
                    if let moon { MoonWidgetView(previewFamily:.accessoryInline,entry:moon).frame(height:22) }
                }.foregroundStyle(.white)
                if let moon {
                    Text(verbatim:"The Moon: Home Screen, Lock Screen, night vision").font(.caption)
                    HStack(spacing:16) {
                        moonCard(.systemSmall,moon,size:CGSize(width:126,height:126))
                        moonCard(.systemSmall,MoonEntry(date:moon.date,park:moon.park,nightVision:true),size:CGSize(width:126,height:126))
                        moonCard(.accessoryCircular,moon,size:CGSize(width:68,height:68))
                    }
                    moonCard(.accessoryRectangular,moon,size:CGSize(width:160,height:72)).foregroundStyle(.white)
                }
                Text(verbatim:"A park's closure (illustrative text)").font(.caption)
                HStack(spacing:24) {
                    TonightWidgetView(previewFamily:.accessoryCircular,entry:with(entry,closure:sample)).frame(width:68,height:68)
                    TonightWidgetView(previewFamily:.accessoryRectangular,entry:with(entry,closure:sample)).frame(width:160,height:72)
                }.foregroundStyle(.white)
                TonightWidgetView(previewFamily:.accessoryInline,entry:with(entry,closure:sample)).frame(height:22).foregroundStyle(.white)
                card(.systemSmall,with(entry,closure:sample),height:158)
                card(.systemMedium,with(entry,closure:sample),height:158)
                card(.systemLarge,with(entry,closure:sample),height:338)
                Text(verbatim:"Set to one park: no \"2 of 3\"").font(.caption)
                card(.systemMedium,with(entry,closure:nil,pinned:true),height:158)
                }.ownType()
            } else if extraLarge {
                VStack(alignment:.leading,spacing:20) {
                card(.systemExtraLarge,entry,height:330).frame(maxWidth:715+32)
                Text("Night vision").font(.caption)
                card(.systemExtraLarge,TonightEntry(date:entry.date,night:entry.night,nightVision:true,week:entry.week,month:entry.month,position:entry.position,savedCount:entry.savedCount),height:330).frame(maxWidth:715+32)
                }.ownType()
            } else if large {
                VStack(alignment:.leading,spacing:20) {
                card(.systemLarge,entry,height:338)
                Text("Night vision").font(.caption)
                card(.systemLarge,TonightEntry(date:entry.date,night:entry.night,nightVision:true,week:entry.week,month:entry.month,position:entry.position,savedCount:entry.savedCount),height:338)
                Text(verbatim:"Tinted Home Screen (vibrant rendering, simulated)").font(.caption)
                card(.systemLarge,entry,height:338,mode:.vibrant).saturation(0).colorMultiply(Color(red:0.75,green:0.85,blue:1))
                }.ownType()
            } else {
                VStack(alignment:.leading,spacing:20) {
                card(.systemSmall,entry,height:158)
                card(.systemMedium,entry,height:158)
                HStack(spacing:24) {
                    TonightWidgetView(previewFamily:.accessoryCircular,entry:entry).frame(width:68,height:68)
                    TonightWidgetView(previewFamily:.accessoryRectangular,entry:entry).frame(maxWidth:.infinity).frame(height:80)
                }
                Text(verbatim:"StandBy at night (vibrant rendering, red tint, simulated)").font(.caption)
                standBy(HStack(spacing:12) { card(.systemSmall,entry,height:158,mode:.vibrant); card(.systemSmall,TonightEntry(date:entry.date,night:entry.night,nightVision:true),height:158,mode:.vibrant) })
                standBy(card(.systemMedium,entry,height:158,mode:.vibrant))
                }.ownType()
            }
            Text(verbatim:"Content preview. Check the actual Home Screen, Lock Screen and StandBy hosts on device.").font(.caption)
        }.padding(24) }.defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-nyx-bottom") ? .bottom : .top).background(Color.black)
    }
}
#endif
/// The eyebrow in a view of its own, so that its smaller step follows the text size where it is drawn: a layout that
/// caps the text size around it ("the lines keep the default size") caps the eyebrow too, and never meets one set for
/// the larger size outside.
private struct EyebrowLine:View {
    let text:Text
    /// The eyebrow's smaller step: about four fifths of caption 2, following Dynamic Type.
    @ScaledMetric(relativeTo:.caption2) private var small=8.8
    var body:some View {
        let caps=Lettering.spaced,regular=Font.caption2.weight(.medium),smaller=Font.system(size:small,weight:.medium)
        ViewThatFits(in:.horizontal) {
            text.textCase(caps ? .uppercase : nil).tracking(caps ? 0.8 : 0).font(regular).lineLimit(1)
            text.textCase(caps ? .uppercase : nil).tracking(caps ? 0.8 : 0).font(smaller).lineLimit(1)
            text.textCase(caps ? .uppercase : nil).font(smaller).lineLimit(2).minimumScaleFactor(0.8)
        }
    }
}

/// Here and not beside `WeekBest.label`: only a widget needs it, and Vision Pro, which compiles that file, would carry its words unused.
nonisolated extension WeekBest {
    /// The same in fewer words, where the whole does not fit ("Best: Sat · 85").
    static func short(_ week: [Night]) -> String? {
        guard let best = NightPlanner.best(week), let first = week.first else { return nil }
        if everyNight(week, best: best) { return String(localized: "Best: every night", comment: "Short form of \"Best this week: every night\", under a widget's seven nights: they all score the same.") }
        if best.id == first.id { return String(localized: "Best: tonight") }
        return String(localized: "Best: \(best.id.formatted(best.park.nightStyle().weekday(.abbreviated))) · \(best.score.value)")
    }
}
