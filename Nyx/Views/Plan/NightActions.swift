import SwiftUI
import SwiftData

// MARK: Add to Calendar

/// "Add to Calendar" for one chosen night: the system's own event editor, filled in with the
/// park, the hours of true darkness and the score as Nyx last saw it (the trip planner's draft).
/// The editor runs outside Nyx, so no calendar permission is asked and nothing is read.
/// Used on a park's selected night; the calendar's night peek and breakdown can place it too.
struct AddNightToCalendar: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    let night: Night
    /// Centred under a centred column (a park page's night); leading in a list of actions.
    var alignment=Alignment.leading
    @State private var editing=false
    var body: some View {
        Button { editing=true } label:{
            Label("Add to Calendar",systemImage:"calendar.badge.plus").font(.subheadline)
                .frame(maxWidth:.infinity,minHeight:44,alignment:alignment).contentShape(Rectangle())
        }
        .buttonStyle(.nyxAction).foregroundStyle(palette.ink)
        .accessibilityLabel(String(localized:"Add \(night.park.shortName) on \(night.park.dayLabel(night.id)) to Calendar"))
        .accessibilityHint("Opens a calendar event to review and save. Nyx does not read your calendars.")
        .accessibilityInputLabels([Text("Add to Calendar"),Text("Calendar")])
        .sheet(isPresented:$editing) {
            CalendarEditor(draft:CalendarDraft(night:night,closure:model.closure(night.park),danger:model.danger(night.park))) { editing=false }.ignoresSafeArea().nyxPresentation()
        }
    }
}

// MARK: Directions

/// Apple Maps, opened at the person's tap with driving directions (`maps://?daddr=…&dirflg=d`,
/// through `openURL`). Nyx sends nothing and uses no MapKit; Maps takes it from there. The one
/// builder for every "Directions" in the app: the viewing-spot rows and the river panel.
nonisolated enum MapsLink {
    static func directions(latitude:Double,longitude:Double)->URL? {
        var components=URLComponents()
        components.scheme="maps"
        components.queryItems=[URLQueryItem(name:"daddr",value:"\(latitude),\(longitude)"),URLQueryItem(name:"dirflg",value:"d")]
        return components.url
    }
    static func directions(_ spot:ViewingSpot)->URL? { directions(latitude:spot.latitude,longitude:spot.longitude) }
    /// A pin, not a route (`maps://?ll=…&q=…`): for a dark area, where nobody has checked for a road.
    static func pin(latitude:Double,longitude:Double,label:String)->URL? {
        var components=URLComponents()
        components.scheme="maps"
        components.queryItems=[URLQueryItem(name:"ll",value:"\(latitude),\(longitude)"),URLQueryItem(name:"q",value:label)]
        return components.url
    }
    /// The viewing spot a park's chosen night offers directions to: the first nps.gov describes as
    /// step-free, else the first partly step-free one, else the park's first spot. Nil without spots.
    static func spot(for park:Park,access:AccessData = .shared)->(spot:ViewingSpot,stepFree:SpotAccess.Level?)? {
        let level={ (spot:ViewingSpot) in access.access(park:park.id,spot:spot.name)?.stepFree }
        if let spot=park.viewingSpots.first(where:{ level($0) == .yes }) { return (spot,.yes) }
        if let spot=park.viewingSpots.first(where:{ level($0) == .partial }) { return (spot,.partial) }
        return park.viewingSpots.first.map { ($0,nil) }
    }
    /// What VoiceOver says for the row: the spot, its step-free access when documented, the park, and Maps.
    static func spokenLabel(spot:String,park:String,stepFree:SpotAccess.Level?)->String {
        switch stepFree {
        case .yes: String(localized:"Directions to \(spot), step-free, \(park), in Maps")
        case .partial: String(localized:"Directions to \(spot), partly step-free, \(park), in Maps")
        default: String(localized:"Directions to \(spot), \(park), in Maps")
        }
    }
}
/// "Directions to <spot>" under a park's chosen night, where the night is decided: a quiet text
/// row, not another full-width button. A park a car cannot reach shows its access note instead.
struct NightDirections: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    let park:Park
    /// What the row offers for a park: its access note when a car cannot reach it, directions to
    /// the chosen spot, or nothing when the park lists no viewing spot.
    enum Offer: Equatable {
        case accessNote
        case directions(spot:String,url:URL,stepFree:SpotAccess.Level?)
        case nothing
    }
    static func offer(for park:Park,access:AccessData = .shared)->Offer {
        guard park.drivable else { return .accessNote }
        guard let choice=MapsLink.spot(for:park,access:access), let url=MapsLink.directions(choice.spot) else { return .nothing }
        return .directions(spot:choice.spot.name,url:url,stepFree:choice.stepFree)
    }
    var body: some View {
        switch Self.offer(for:park) {
        case .accessNote:
            AccessNoteLabel(park:park).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        case .nothing:
            // Said rather than left as a blank row under the divider: a road park with no viewing spot listed yet.
            Text(park.noViewingSpot)
                .font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        case .directions(let spot,let url,let stepFree):
            Button { openURL(url) } label:{
                // The step-free glyph rides in the text, so it wraps with the words; at accessibility
                // sizes the turn glyph would take a column of its own, so the words stand alone.
                // A partly step-free spot says so in words, never with the step-free glyph alone,
                // so what is seen and what VoiceOver hears agree.
                let line=switch stepFree {
                case .yes: Text("\(Text("Directions to \(spot)")) \(Image(systemName:"figure.roll"))")
                case .partial: Text("Directions to \(spot) · partly step-free")
                default: Text("Directions to \(spot)")
                }
                Group {
                    if typeSize.isAccessibilitySize { line.fixedSize(horizontal:false,vertical:true) }
                    else { Label { line.fixedSize(horizontal:false,vertical:true) } icon:{ Image(systemName:"arrow.triangle.turn.up.right.diamond").accessibilityHidden(true) } }
                }
                    .font(.footnote.weight(.medium)).multilineTextAlignment(.leading)
                    .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).foregroundStyle(palette.ink)
            .accessibilityLabel(MapsLink.spokenLabel(spot:spot,park:park.shortName,stepFree:stepFree))
            .accessibilityHint("Opens Apple Maps with driving directions. Nyx sends nothing.")
            .accessibilityInputLabels([Text("Directions"),Text("Maps")])
        }
    }
}

// MARK: Keep this night

/// What a new journal entry starts from when a night is kept: the park, the night it began on,
/// the park's estimated Bortle class as the observed default, and one line with the score and
/// the Moon, which the person can keep or replace.
nonisolated struct JournalPrefill: Equatable, Identifiable, Sendable {
    var id: String { "\(parkID)-\(Int(date.timeIntervalSince1970))" }
    let parkID: String
    let date: Date
    let observedBortle: Int
    let notes: String
    init(parkID: String, date: Date, observedBortle: Int, notes: String) {
        self.parkID=parkID; self.date=date; self.observedBortle=observedBortle; self.notes=notes
    }
    init(night: Night) {
        self.init(parkID:night.park.id,date:night.park.evening(night.id),observedBortle:night.park.bortleEstimate,notes:Self.note(score:night.score,moon:night.sky.moon))
    }
    /// The first line of a kept night, one way wherever a night is kept: "Nyx scored this night 88,
    /// Excellent. Waxing crescent, 23% lit."
    nonisolated static func note(score: DarknessScore, moon: MoonPhase) -> String {
        String(localized:"Nyx scored this night \(score.value), \(score.band.label). \(moon.name), \(moon.litText).")
    }
}
/// Field mode remembers the nights it was used at each park, so the park's page can offer
/// "Keep this night" the morning after. Only the park and the night are kept, on this iPhone.
@MainActor enum KeepThisNight {
    static let key="fieldNights"
    /// The journal's store, handed over by the screens that have it, for field mode's own sheet
    /// (field mode is presented over the app and does not inherit the app's environment).
    static weak var container: ModelContainer?
    static func record(park: Park, night: Date, defaults: UserDefaults = .standard) {
        var nights=defaults.dictionary(forKey:key) as? [String:Double] ?? [:]
        nights[park.id]=park.evening(night).timeIntervalSince1970
        defaults.set(nights,forKey:key)
    }
    static func fieldNight(park: Park, defaults: UserDefaults = .standard) -> Date? {
        (defaults.dictionary(forKey:key) as? [String:Double])?[park.id].map { Date(timeIntervalSince1970:$0) }
    }
    /// True the morning after a night in the field: that night has ended (after sunrise), the next
    /// has not begun (before sunset), and nothing is in the journal for it yet.
    nonisolated static func offersMorningAfter(fieldNight: Date?, lastNightBegun: Date, nightIsOver: Bool, journaled: Bool, calendar: Calendar) -> Bool {
        guard let fieldNight, nightIsOver, !journaled else { return false }
        return calendar.isDate(fieldNight,inSameDayAs:lastNightBegun)
    }
}
/// The button that opens the journal editor prefilled with a night.
struct KeepThisNightButton: View {
    let prefill: JournalPrefill
    var prominent=true
    @State private var editing: JournalPrefill?
    var body: some View {
        Button { editing=prefill } label:{
            Label("Keep this night",systemImage:"book.closed").font(.headline).padding(.horizontal,10)
        }
        .secondaryAction(bordered:!prominent)
        .accessibilityHint("Opens a journal entry for this night, with the park, the date and the score filled in.")
        .accessibilityInputLabels([Text("Keep this night"),Text("Journal")])
        .sheet(item:$editing) { prefill in
            NavigationStack { JournalEditorView(prefill:prefill) { ReviewPrompt.noteFieldNightKept() } }.nyxPresentation()
        }
    }
}
/// On a park's page the morning after a night in field mode: "Keep this night", until the night
/// is in the journal or the next night begins. `-nyx-keep-night` shows it in DEBUG captures.
struct KeepThisNightOffer: View {
    @Environment(PlanModel.self) private var model
    let park: Park
    var body: some View {
        // The journal is asked about the last night begun only, again when it changes.
        LastNightOffer(park:park,last:park.lastNightBegun(at:model.present))
    }
}
private struct LastNightOffer: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    /// At most one of the park's entries on that day, by the park's calendar: enough to know the night
    /// is kept, without holding every entry of the park and its photos. Updated as entries are saved.
    @Query private var kept: [JournalEntry]
    let park: Park
    let last: Date
    init(park: Park, last: Date) {
        self.park=park; self.last=last
        let id=park.id, start=park.calendar.startOfDay(for:last)
        let end=park.calendar.date(byAdding:.day,value:1,to:start) ?? start.addingTimeInterval(86_400)
        var descriptor=FetchDescriptor<JournalEntry>(predicate:#Predicate { $0.parkID == id && $0.date >= start && $0.date < end })
        descriptor.fetchLimit=1
        _kept=Query(descriptor)
    }
    private var night: Night? {
        let now=model.present
        let candidate=model.night(park,on:last)
        let journaled=kept.first != nil
        if DebugScenario.isEnabled("keep-night") { return journaled ? nil : candidate }
        return KeepThisNight.offersMorningAfter(fieldNight:KeepThisNight.fieldNight(park:park),lastNightBegun:last,
            nightIsOver:FieldNight.isOver(candidate.sky,at:now),journaled:journaled,calendar:park.calendar) ? candidate : nil
    }
    var body: some View {
        // Never offered when the journal could not open: the entry would be gone on the next launch.
        if !model.journalUnavailable, let night {
            VStack(spacing:6) {
                Text("You were here last night.").font(.subheadline).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                KeepThisNightButton(prefill:JournalPrefill(night:night))
            }
        }
    }
}
#Preview("Keep this night") {
    let m=PlanModel()
    if let p=m.home { KeepThisNightButton(prefill:JournalPrefill(night:m.night(p))).padding().background(.black).environment(m).preferredColorScheme(.dark) }
}
#Preview("Directions · step-free, roadless, partly step-free, undocumented") {
    let parks=(try? ParkData.load()) ?? []
    VStack(alignment:.leading,spacing:12) {
        ForEach(["meve","drto","jotr","acad"],id:\.self) { id in if let p=parks.first(where:{ $0.id==id }) { NightDirections(park:p) } }
    }.padding().background(.black).preferredColorScheme(.dark)
}
#Preview("Directions · AX5") {
    let parks=(try? ParkData.load()) ?? []
    VStack(alignment:.leading,spacing:12) {
        ForEach(["meve","jotr"],id:\.self) { id in if let p=parks.first(where:{ $0.id==id }) { NightDirections(park:p) } }
    }.padding().background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
}
#Preview("Add to Calendar") {
    let m=PlanModel()
    if let p=m.home { AddNightToCalendar(night:m.night(p)).padding().background(.black).environment(m).preferredColorScheme(.dark) }
}
