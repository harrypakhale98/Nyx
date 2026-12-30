import AppIntents
import CoreLocation
import SwiftUI
import WidgetKit

@main struct NyxWidgetsBundle:WidgetBundle {
    var body:some Widget { TonightWidget();MoonWidget();NightVisionControl();FieldModeControl();TonightControl();FieldLiveActivity();FieldAlarmLiveActivity() }
}
struct TonightProvider:AppIntentTimelineProvider {
    /// The same sample sky as the gallery, so the system's redacted placeholder has the real shape
    /// of the widget rather than the empty state's copy.
    func placeholder(in context:Context)->TonightEntry {
        var builder=TonightTimeline(snapshot:SavedSkySnapshot.sample,large:Self.large(context.family))
        var entry=builder.entry(at:.now)
        // The sample sky says nothing of its park's closures.
        entry.unchecked=false
        return entry
    }
    func snapshot(for configuration:TonightWidgetIntent,in context:Context) async -> TonightEntry {
        let saved=SharedSettings.read()
        var snapshot=saved
        // The widget gallery shows a real sky (Joshua Tree tonight, with its usual clouds), not "save a park".
        let sample=context.isPreview && (snapshot?.parks.isEmpty ?? true) && configuration.park == nil
        if sample { snapshot=SavedSkySnapshot.sample }
        var builder=TonightTimeline(snapshot:snapshot,large:Self.large(context.family),pinned:Self.park(configuration.park,snapshot:saved),
                                    unsaved:Self.unsaved(configuration.park,snapshot:saved))
        // The gallery shows tonight; a placed widget shows the night its buttons moved to.
        if !context.isPreview { builder.stepScope=Self.stepScope(configuration,family:context.family) } else { builder.preview=true }
        var entry=builder.entry(at:.now)
        if sample { entry.unchecked=false }
        return entry
    }
    /// Previous and next night on the medium and large widgets, kept per setting and size; nil elsewhere.
    static func stepScope(_ configuration:TonightWidgetIntent,family:WidgetFamily)->String? {
        let name:String
        switch family {
        case .systemMedium: name="medium"
        case .systemLarge: name="large"
        default: return nil
        }
        return WidgetNightStep.scope(place:configuration.park?.id,family:name)
    }
    /// The month's calendar is drawn in the large, extra-large and (iOS 27, iPad) portrait extra-large widgets.
    static func large(_ family:WidgetFamily)->Bool {
        if #available(iOS 27.0,*), family == .systemExtraLargePortrait { return true }
        return family == .systemLarge || family == .systemExtraLarge
    }
    /// The park a widget was set to follow, from the bundled library, or a followed spot from the snapshot.
    static func park(_ entity:ParkEntity?,snapshot:SavedSkySnapshot?)->Park? {
        guard let entity else { return nil }
        return ParkLibrary.place(entity.id,snapshot:snapshot)
    }
    /// The name of the place a widget or the control was set to when it no longer resolves: a saved
    /// spot deleted or a place abroad unsaved (the extension knows only the followed ones). The 63
    /// parks are bundled and always resolve. Nil when nothing was set or it resolves.
    static func unsaved(_ entity:ParkEntity?,snapshot:SavedSkySnapshot?)->String? {
        // Without a snapshot (Nyx not opened since install) nothing is known to be unsaved.
        guard let entity, let snapshot, entity.id.contains(":"), ParkLibrary.place(entity.id,snapshot:snapshot) == nil else { return nil }
        // A setting restored without its place keeps only the id: no name rather than the id itself.
        return entity.name == entity.id ? "" : entity.name
    }
    /// Hourly entries, plus one a second past each shown park's sunrise (`TonightTimeline.turnovers`),
    /// so "tonight" turns over at the park's own sunrise rather than at the next hour, one at each edge
    /// of a promising dusk, where the Smart Stack relevance changes, one as each park's clouds turn
    /// old (`TonightTimeline.ageMoments`), so "No recent forecast" shows on time, and on the large widget
    /// around a meteor shower's peak one as each park's true darkness ends (`TonightTimeline.showerMoments`).
    func timeline(for configuration:TonightWidgetIntent,in context:Context) async -> Timeline<TonightEntry> {
        let now=Date.now, snapshot=SharedSettings.read()
        var builder=TonightTimeline(snapshot:snapshot,large:Self.large(context.family),pinned:Self.park(configuration.park,snapshot:snapshot),
                                    unsaved:Self.unsaved(configuration.park,snapshot:snapshot))
        builder.stepScope=Self.stepScope(configuration,family:context.family)
        let hour=Calendar.current.dateInterval(of:.hour,for:now)?.end ?? now.addingTimeInterval(3600)
        let end=hour.addingTimeInterval(23*3600)
        let edges=builder.duskWindows(from:now,nights:2).flatMap { [$0.start,$0.end] }.filter { $0>now && $0<end }+builder.showerMoments(from:now,to:end)
        let dates=Set([now]+(0..<24).map { hour.addingTimeInterval(Double($0)*3600) }+edges+builder.turnovers(from:now,to:end)+builder.ageMoments(from:now,to:end)).sorted()
        return Timeline(entries:dates.map { builder.entry(at:$0) },policy:.after(end))
    }
    /// The Smart Stack's own hints (iOS 18+): the dusk of each Good or better night in the next
    /// two weeks at a saved park, and the park itself (its first viewing spot, 25 km around), for
    /// the default widget and for one set to that park. The system matches the place; Nyx is told
    /// nothing and needs no location permission for it.
    func relevance() async -> WidgetRelevance<TonightWidgetIntent> {
        let snapshot=SharedSettings.read()
        var builder=TonightTimeline(snapshot:snapshot,large:false)
        var attributes=builder.duskWindows(from:.now,nights:14).map { WidgetRelevanceAttribute(configuration:TonightWidgetIntent(),context:.date(interval:$0,kind:.default)) }
        for park in snapshot?.parks ?? [] {
            let pinned=TonightWidgetIntent(park:ParkEntity(park))
            var one=TonightTimeline(snapshot:snapshot,large:false,pinned:park)
            attributes+=one.duskWindows(from:.now,nights:14).map { WidgetRelevanceAttribute(configuration:pinned,context:.date(interval:$0,kind:.default)) }
            // Being at a park that closes every night is no reason to look up tonight's sky there.
            if park.closesAtNight { continue }
            let region=AtPark.region(park)
            attributes+=[WidgetRelevanceAttribute(configuration:TonightWidgetIntent(),context:.location(region)),
                         WidgetRelevanceAttribute(configuration:pinned,context:.location(region))]
        }
        return WidgetRelevance(attributes)
    }
}
struct TonightWidget:Widget {
    /// iPad's portrait extra-large size where the system has it (iOS 27).
    private var families:[WidgetFamily] {
        var families:[WidgetFamily]=[.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline]
        if #available(iOS 27.0,*) { families.append(.systemExtraLargePortrait) }
        return families
    }
    var body:some WidgetConfiguration {
        // The same kind as before the park setting, so widgets already placed keep working (as "darkest saved park").
        AppIntentConfiguration(kind:WidgetSelection.kind,intent:TonightWidgetIntent.self,provider:TonightProvider()) { entry in TonightWidgetView(entry:entry) }
            .configurationDisplayName("Tonight's sky").description("The darkest sky among your saved places, or one place you choose, with forecast limits and closures shown.")
            // Extra large appears only on iPad: tonight and the month side by side (portrait: tonight above the month).
            .supportedFamilies(families)
    }
}

// MARK: The Moon

struct MoonProvider:AppIntentTimelineProvider {
    func placeholder(in context:Context)->MoonEntry { .placeholder() }
    func snapshot(for configuration:MoonWidgetIntent,in context:Context) async -> MoonEntry {
        let snapshot=SharedSettings.read()
        // The gallery on a fresh install, with no place set or saved: the Moon at Joshua Tree, with its rise or set.
        if context.isPreview, configuration.park == nil, snapshot?.parks.isEmpty ?? true { return .placeholder() }
        return MoonEntry(date:.now,park:Self.park(configuration.park,snapshot:snapshot),nightVision:SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey),
                         unsaved:TonightProvider.unsaved(configuration.park,snapshot:snapshot))
    }
    /// Every hour for a day, plus each rise and set and sunrise turnover (`MoonEntry.moments`), so "up
    /// now", the next event and the night's lit fraction turn over on time.
    func timeline(for configuration:MoonWidgetIntent,in context:Context) async -> Timeline<MoonEntry> {
        let now=Date.now, snapshot=SharedSettings.read()
        let park=Self.park(configuration.park,snapshot:snapshot), vision=SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey)
        // A deleted spot or unsaved place abroad: one entry that says so, as the Tonight widget does.
        if let unsaved=TonightProvider.unsaved(configuration.park,snapshot:snapshot) {
            return Timeline(entries:[MoonEntry(date:now,park:nil,nightVision:vision,unsaved:unsaved)],policy:.never)
        }
        let nights=park.map(MoonNights.init)
        let (dates,end)=MoonEntry.moments(from:now,park:park,nights:nights)
        return Timeline(entries:dates.map { MoonEntry(date:$0,park:park,nightVision:vision,nights:nights) },policy:.after(end))
    }
    /// The chosen park, else the first saved park; with neither, the gallery's preview shows Joshua
    /// Tree (`snapshot`) and a placed widget the phase alone.
    static func park(_ entity:ParkEntity?,snapshot:SavedSkySnapshot?)->Park? {
        if let entity { return ParkLibrary.place(entity.id,snapshot:snapshot) }
        return snapshot?.parks.first
    }
}
/// The Moon on the Home Screen and the Lock Screen: never stale, because it needs no forecast.
struct MoonWidget:Widget {
    var body:some WidgetConfiguration {
        AppIntentConfiguration(kind:"MoonWidget",intent:MoonWidgetIntent.self,provider:MoonProvider()) { entry in MoonWidgetView(entry:entry) }
            .configurationDisplayName("The Moon").description("Tonight's Moon: its phase, how much is lit, and when it rises or sets at your place.")
            .supportedFamilies([.systemSmall,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}

// MARK: Controls

struct NightVisionControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"NightVisionControl",provider:NightVisionProvider()) { value in
            // The state reads in both word and symbol, with the in-app switch's own lamp: "On" with a
            // filled flashlight, "Off" with an outline. The circled glyph keeps it apart from the system Flashlight.
            ControlWidgetToggle(isOn:value,action:NightVisionIntent()) { Text("Night vision") } valueLabel:{ isOn in
                if isOn { Label("On",systemImage:"flashlight.on.circle.fill") } else { Label("Off",systemImage:"flashlight.off.circle") }
            }
        }.displayName("Night vision").description("Turns Nyx red to keep your eyes used to the dark.")
    }
}
/// Opens field mode for the last park used in the field, or the starting park.
struct FieldModeControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"FieldModeControl") {
            ControlWidgetButton(action:OpenFieldModeIntent()) { Label("Field mode",systemImage:"scope") }
        }.displayName("Field mode").description("Open Nyx's dark, red field screen for tonight.")
    }
}
struct NightVisionProvider:ControlValueProvider {
    var previewValue:Bool { false }
    func currentValue() async throws -> Bool { SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey) }
}
/// "Tonight 93": tonight's score at a park (the darkest saved park unless one is chosen), read
/// from the widgets' snapshot. A tap opens that park. Read only: it changes nothing.
struct TonightControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind:WidgetSelection.controlKind,provider:TonightControlProvider()) { value in
            ControlWidgetButton(action:OpenTonightParkIntent(parkID:value.parkID)) {
                Label {
                    Text(value.score.map { String(localized:"Tonight \($0)") } ?? String(localized:"Tonight"))
                    Text(value.subtitle)
                } icon:{ Image(systemName:value.symbol) }
            }
        }.displayName("Tonight's score").description("Tonight's darkness score at your darkest saved place, or a place you choose.")
    }
}
struct TonightControlProvider:AppIntentControlValueProvider {
    func previewValue(configuration:TonightControlIntent)->TonightControlValue { TonightControlValue(parkID:nil,name:"Joshua Tree",score:93,symbol:"moon.stars") }
    func currentValue(configuration:TonightControlIntent) async throws -> TonightControlValue {
        let snapshot=SharedSettings.read()
        if TonightProvider.unsaved(configuration.park,snapshot:snapshot) != nil { return .unsaved }
        return TonightControlValue(snapshot:snapshot,pinned:TonightProvider.park(configuration.park,snapshot:snapshot),now:.now)
    }
}
#Preview(as:.systemSmall) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:false) }
#Preview(as:.systemMedium) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:true) }
#Preview(as:.systemLarge) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:false) }
#Preview(as:.accessoryCircular) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:false) }
#Preview(as:.accessoryRectangular) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:false) }
#Preview(as:.accessoryInline) { TonightWidget() } timeline:{ TonightEntry(date:.now,night:nil,nightVision:false) }
#Preview(as:.systemSmall) { MoonWidget() } timeline:{ MoonEntry(date:.now,park:nil,nightVision:false) }
#Preview(as:.accessoryRectangular) { MoonWidget() } timeline:{
    MoonEntry(date:.now,park:SavedSkySnapshot.sample?.parks.first,nightVision:false)
    MoonEntry(date:.now,park:nil,nightVision:false)
}
#if DEBUG
extension TonightProvider {
    /// Joshua Tree tonight with a closure (illustrative words), for the closure mark's previews.
    static var closureSample:TonightEntry {
        var builder=TonightTimeline(snapshot:SavedSkySnapshot.sample,large:false)
        var entry=builder.entry(at:.now)
        entry.closure="Keys View Road closed at night"
        return entry
    }
}
extension TonightProvider {
    /// Joshua Tree with its night buttons, moved `offset` nights ahead, for the night buttons' previews.
    static func steppedSample(offset:Int,large:Bool,closure:String?=nil)->TonightEntry {
        var builder=TonightTimeline(snapshot:SavedSkySnapshot.sample,large:large)
        var entry=builder.entry(at:.now)
        entry.stepScope=WidgetNightStep.scope(place:nil,family:large ? "large" : "medium")
        entry.offset=offset
        entry.closure=closure
        return entry
    }
}
#Preview("Night buttons · tonight, three ahead, the last night",as:.systemMedium) { TonightWidget() } timeline:{
    TonightProvider.steppedSample(offset:0,large:false)
    TonightProvider.steppedSample(offset:3,large:false)
    TonightProvider.steppedSample(offset:6,large:false)
}
#Preview("Night buttons · large, with a closure",as:.systemLarge) { TonightWidget() } timeline:{
    TonightProvider.steppedSample(offset:0,large:true,closure:"Keys View Road closed at night")
    TonightProvider.steppedSample(offset:4,large:true,closure:"Keys View Road closed at night")
    TonightProvider.steppedSample(offset:6,large:true)
}
#Preview("Closure",as:.systemSmall) { TonightWidget() } timeline:{ TonightProvider.closureSample }
#Preview("Closure",as:.accessoryRectangular) { TonightWidget() } timeline:{ TonightProvider.closureSample }
#Preview("Closure",as:.accessoryCircular) { TonightWidget() } timeline:{ TonightProvider.closureSample }
#Preview("Closure",as:.accessoryInline) { TonightWidget() } timeline:{ TonightProvider.closureSample }
extension TonightProvider {
    /// Joshua Tree with the notes under its score (`FaceNote`), for their previews.
    static func notedSample(unchecked:Bool=false,old:Bool=false,off:Bool=false,polar:Bool=false,danger:String?=nil,large:Bool=false)->TonightEntry {
        var builder=TonightTimeline(snapshot:SavedSkySnapshot.sample,large:large)
        var entry=polar ? polarSample ?? builder.entry(at:.now) : builder.entry(at:.now)
        entry.unchecked=unchecked; entry.cloudsOld=old; entry.forecastsOff=off; entry.danger=danger
        return entry
    }
    /// A danger alert's words, illustrative only, for the previews.
    static let heat="Extreme heat. Carry water and avoid hiking after 10 a.m."
    /// Denali on a June night, with no true darkness.
    static var polarSample:TonightEntry? {
        guard let dena=(try? ParkData.load())?.first(where:{ $0.id == "dena" }),
              let june=dena.calendar.date(from:DateComponents(year:2026,month:6,day:20,hour:22)) else { return nil }
        var builder=TonightTimeline(snapshot:SavedSkySnapshot(parks:[dena],forecasts:[:]),large:true)
        return builder.entry(at:june)
    }
}
#Preview("Notes · closures not checked, old forecast, forecasts off",as:.systemSmall) { TonightWidget() } timeline:{
    TonightProvider.notedSample(unchecked:true)
    TonightProvider.notedSample(old:true)
    TonightProvider.notedSample(old:true,off:true)
}
#Preview("Notes · closures not checked, old forecast",as:.systemMedium) { TonightWidget() } timeline:{
    TonightProvider.notedSample(unchecked:true)
    TonightProvider.notedSample(old:true)
    // Two notes share the line: closures not checked first, then an old forecast, or no true darkness.
    TonightProvider.notedSample(unchecked:true,old:true)
    TonightProvider.notedSample(unchecked:true,polar:true)
}
#Preview("Notes · old forecast",as:.systemLarge) { TonightWidget() } timeline:{ TonightProvider.notedSample(old:true,large:true) }
#Preview("Notes · closures not checked",as:.accessoryRectangular) { TonightWidget() } timeline:{ TonightProvider.notedSample(unchecked:true) }
#Preview("Danger alert",as:.systemSmall) { TonightWidget() } timeline:{ TonightProvider.notedSample(danger:TonightProvider.heat); TonightProvider.notedSample(old:true,danger:TonightProvider.heat) }
#Preview("Danger alert",as:.systemMedium) { TonightWidget() } timeline:{ TonightProvider.notedSample(old:true,danger:TonightProvider.heat) }
#Preview("Danger alert",as:.systemLarge) { TonightWidget() } timeline:{ TonightProvider.notedSample(danger:TonightProvider.heat,large:true) }
#Preview("Danger alert",as:.accessoryRectangular) { TonightWidget() } timeline:{ TonightProvider.notedSample(danger:TonightProvider.heat); TonightProvider.notedSample(old:true,danger:TonightProvider.heat) }
#Preview("Danger alert",as:.accessoryCircular) { TonightWidget() } timeline:{ TonightProvider.notedSample(danger:TonightProvider.heat) }
#Preview("Danger alert",as:.accessoryInline) { TonightWidget() } timeline:{ TonightProvider.notedSample(danger:TonightProvider.heat) }
#Preview("No true darkness · Denali in June",as:.systemSmall) { TonightWidget() } timeline:{ TonightProvider.polarSample ?? TonightProvider.notedSample() }
#Preview("No true darkness · Denali in June",as:.systemLarge) { TonightWidget() } timeline:{ TonightProvider.polarSample ?? TonightProvider.notedSample(large:true) }
#Preview("No true darkness · Denali in June",as:.accessoryRectangular) { TonightWidget() } timeline:{ TonightProvider.polarSample ?? TonightProvider.notedSample() }
#endif
#if DEBUG
extension TonightProvider {
    /// The large widget at `day` (park time, evening) among three saved places, for the shower line's previews; `closures`
    /// illustrative only.
    static func showerSample(_ day:String,saved:[String]=["bibe","jotr","acad"],closures:[String:String]=[:])->TonightEntry {
        let parks=((try? ParkData.load()) ?? []).filter { saved.contains($0.id) }
        var snapshot=SavedSkySnapshot(parks:parks,forecasts:[:],closures:closures)
        snapshot.checkedParkIDs=saved
        var builder=TonightTimeline(snapshot:snapshot,large:true)
        let date=(try? Date("\(day)T20:00:00Z",strategy:.iso8601)) ?? .now
        return builder.entry(at:date)
    }
}
#Preview("Next meteor shower · Geminids, Quadrantids, Perseids, none",as:.systemLarge) { TonightWidget() } timeline:{
    TonightProvider.showerSample("2026-12-10")
    TonightProvider.showerSample("2026-12-31")
    TonightProvider.showerSample("2027-08-09")
    TonightProvider.showerSample("2027-02-20")
}
#Preview("Next meteor shower · a closure, a park that closes at night",as:.systemLarge) { TonightWidget() } timeline:{
    TonightProvider.showerSample("2026-12-10",closures:["bibe":"Ross Maxwell Scenic Drive closed","jotr":"Keys View Road closed","acad":"Park Loop Road closed"])
    TonightProvider.showerSample("2026-12-10",saved:["whsa"])
}
#endif
