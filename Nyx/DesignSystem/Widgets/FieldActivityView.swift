import AlarmKit
import SwiftUI
import WidgetKit

/// The Live Activity's faces, shared by the widget extension and the app's DEBUG review screen.
/// Black, quiet, one figure: the countdown to the next milestone. Under it the night as a line
/// from dusk to dawn that fills by itself, so the activity stays true between updates. When its
/// countdown has run out with no update (stale), Nyx cannot know which moment is next while the
/// phone sleeps: the faces then list the night's remaining times, which stay true, and name none
/// of them next.
struct FieldActivityColors {
    let nightVision: Bool
    /// The app's night look: the red it chose (brighter by choice or under Increase Contrast).
    let look: NightLook
    init(nightVision: Bool, contrast: ColorSchemeContrast = .standard) {
        self.nightVision=nightVision; look=NightLook(contrast:contrast,nightVision:nightVision)
    }
    var ink: Color { look.ink }
    var accent: Color { look.accent }
    /// Night vision keeps full red for secondary text: red is already dim, and any less fails contrast at caption sizes.
    var muted: Color { nightVision ? ink : ink.opacity(look.highContrast ? 0.9 : 0.7) }
    var track: Color { ink.opacity(0.22) }
    /// The warning glyph's warm red, as in the app (`NyxPalette.cautionColor`); the red itself in night vision.
    var caution: Color { nightVision ? ink : NyxPalette.cautionColor }
}

struct FieldActivityLockView: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.fieldParkZone) private var parkZone
    private var colors: FieldActivityColors { FieldActivityColors(nightVision:state.nightVision,contrast:contrast) }
    /// Two lines of the score's caption: as much as the score line may take beside the park's name.
    @ScaledMetric(relativeTo:.caption) private var scoreLines=34.0
    /// What the park's name keeps however long the score line: the score is laid out first and the
    /// name truncates, but never to less than a word or two. The zone mark beside it is extra, and the
    /// floor grows with the text up to `nameRoomMax`, past which the score's two lines need the room.
    @ScaledMetric(relativeTo:.caption) private var nameRoom=80.0
    private let nameRoomMax=104.0
    /// "Heading out": followed ahead, before true darkness. Sunset, true darkness and the closure.
    private var heading: Bool { state.heading == true && !isStale && !state.finished }
    var body: some View {
        let mark=attributes.shown(state,isStale:isStale)
        VStack(alignment:.leading,spacing:heading ? 8 : 10) {
            // The night's latest score; its day when it is old, so the face is never surer than Nyx.
            // Always shown: laid out before the name. Two lines where the band carries its basis
            // ("Excellent, usual clouds"): wrapped, never cut. A line that needs more ("Gut, frühe
            // Vorschau, Dunst oder Rauch") gives way to the band's one word; where even that needs a third
            // line beside the zone mark ("77 · Excellente (ven.)"), the zone goes under the name to give it
            // room, and the line may shrink a little. VoiceOver still hears the whole line.
            ViewThatFits(in:.vertical) {
                header(mark,zoneUnder:false) { Text(attributes.scoreLine(state)).fixedSize(horizontal:false,vertical:true) }
                header(mark,zoneUnder:false) { Text(attributes.scoreLine(state,short:true)).fixedSize(horizontal:false,vertical:true) }
                header(mark,zoneUnder:true) { Text(attributes.scoreLine(state,short:true)).lineLimit(2).minimumScaleFactor(0.8) }
            }
            .frame(maxHeight:scoreLines)
            .font(.caption.weight(.medium)).foregroundStyle(colors.muted)
            if state.finished {
                Text("The night is over. Rest your eyes.").font(.system(.title3,design:.serif)).foregroundStyle(colors.ink)
            } else if isStale {
                FieldActivitySchedule(attributes:attributes,state:state,colors:colors)
            } else if let mark {
                HStack(alignment:.firstTextBaseline) {
                    // VoiceOver hears the name with the countdown's clock time ("Moonrise, at 9:12 PM").
                    Label { Text(mark.title).lineLimit(1).minimumScaleFactor(0.75) } icon:{ Image(systemName:mark.symbol).accessibilityHidden(true) }
                        .font(.system(.headline,design:.serif)).foregroundStyle(colors.ink).accessibilityHidden(true)
                    Spacer(minLength:8)
                    // One line, laid out before the milestone's name ("in 34:36", "in 2:10:33").
                    FieldActivityTimer(mark:mark,zone:attributes.timeZone,wrapped:true)
                        .lineLimit(1).minimumScaleFactor(0.8).font(.system(.title2,design:.serif)).monospacedDigit().multilineTextAlignment(.trailing)
                        .foregroundStyle(colors.accent).frame(maxWidth:130,alignment:.trailing).layoutPriority(1)
                }
            } else {
                // Past the last mark: only sunrise is left to say, or that the Sun stays up.
                Group {
                    if let sunrise=attributes.sunrise { Text("Sunrise at \(Text(sunrise,style:.time))") }
                    else if let ending=attributes.ending { laterMark(ending) }
                    else { Text(attributes.allNight.line) }
                }.font(.system(.headline,design:.serif)).foregroundStyle(colors.ink)
            }
            if heading {
                // Before arrival: the two times that decide when to be there, and the one line that decides whether to go.
                // Named where both fit whole, else by their symbols (spoken by name), else one to a line: never a cut word.
                // Neither comes under the midnight sun.
                if attributes.sunset != nil || attributes.darkStart != nil {
                    ViewThatFits(in:.horizontal) {
                        HStack(spacing:12) { headingMarks(symbols:false).fixedSize() }
                        HStack(spacing:12) { headingMarks(symbols:true).fixedSize() }
                        VStack(alignment:.leading,spacing:2) { headingMarks(symbols:false) }
                    }.font(.caption).foregroundStyle(colors.muted)
                }
                // VoiceOver hears it with the score, first (`FieldActivityAttributes.spokenScore(_:heading:)`).
                FieldActivityAccess(attributes:attributes,state:state,colors:colors,lines:2)
                    .font(.caption.weight(.medium)).accessibilityHidden(true)
            } else if !state.finished {
                FieldNightLine(attributes:attributes,colors:colors).frame(height:isStale ? 10 : 16)
                if isStale {
                    FieldActivityUpdated(attributes:attributes,state:state).font(.caption2).foregroundStyle(colors.muted)
                } else {
                    let later=Array((mark.map { attributes.after($0) } ?? []).prefix(2))
                    if !later.isEmpty {
                        // Two marks when both fit whole, else one: never a truncated name.
                        ViewThatFits(in:.horizontal) {
                            HStack(spacing:12) { ForEach(later,id:\.date) { laterMark($0) } }
                            laterMark(later[0])
                        }.font(.caption2).foregroundStyle(colors.muted)
                    }
                }
            }
        }
        .padding(16)
        .accessibilityElement(children:.combine)
        .accessibilityValue(state.finished ? Text(verbatim:"") : attributes.spokenNote(parkZone))
        .environment(\.timeZone,attributes.timeZone)
    }
    /// The park's name, its zone where its clock is not this iPhone's, and the score line, laid out first.
    /// `zoneUnder`: the zone under the name (unmarked) rather than beside it, for a score line that needs the room.
    private func header(_ mark:FieldActivityAttributes.Milestone?,zoneUnder:Bool,@ViewBuilder score:()->some View)->some View {
        HStack(spacing:6) {
            Image(systemName:"moon.stars").accessibilityHidden(true)
            // The zone stays with the name, which truncates before the score gives way.
            Group {
                if zoneUnder {
                    VStack(alignment:.leading,spacing:0) {
                        name
                        if !state.finished { FieldZoneMark(attributes:attributes,parkZone:parkZone,at:zoneMoment(mark),dot:false) }
                    }
                } else {
                    HStack(spacing:6) {
                        name
                        if !state.finished { FieldZoneMark(attributes:attributes,parkZone:parkZone,at:zoneMoment(mark)) }
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength:8)
            score()
                .monospacedDigit().multilineTextAlignment(.trailing).layoutPriority(2)
                .accessibilityElement(children:.ignore).accessibilityLabel(attributes.spokenScore(state,heading:heading))
        }
    }
    /// "Tonight at Zion" before arrival where it fits whole, else the park's name alone, which
    /// truncates when it must but keeps its floor. VoiceOver hears the whole line either way.
    private var name: some View {
        let full=heading ? String(localized:"Tonight at \(attributes.parkName)") : attributes.parkName
        return ViewThatFits(in:.horizontal) {
            Text(full).fixedSize()
            if heading { Text(attributes.parkName).fixedSize() }
            Text(attributes.parkName).lineLimit(1).minimumScaleFactor(0.75).frame(minWidth:min(nameRoom,nameRoomMax),alignment:.leading)
        }.accessibilityLabel(full)
    }
    /// The clock time the zone mark names its zone for (the zone's short name can change in the
    /// night): sunset before arrival, sunrise once stale, else the moment counted down to.
    private func zoneMoment(_ mark:FieldActivityAttributes.Milestone?)->Date {
        if heading { return attributes.dusk }
        return isStale ? attributes.dawn : mark?.date ?? attributes.dawn
    }
    private func laterMark(_ item:FieldActivityAttributes.Milestone)->some View {
        HStack(spacing:4) { Text(item.title); Text(item.date,style:.time).monospacedDigit() }.fixedSize()
    }
    /// Sunset and true darkness with their clock times, each where the night has it. `symbols`: each named by its milestone's symbol.
    /// Each is heard once: where the countdown runs to it (sunset, on a night with no true darkness),
    /// its label already says the time.
    @ViewBuilder private func headingMarks(symbols:Bool)->some View {
        if let sunset=attributes.sunset {
            timeMark(String(localized:"Sunset"),symbol:"sunset",sunset,symbols:symbols)
                .accessibilityHidden(attributes.shown(state,isStale:isStale)?.date == sunset)
        }
        if let dark=attributes.darkStart {
            timeMark(String(localized:"True darkness"),symbol:"moon.stars",dark,symbols:symbols)
                .accessibilityHidden(attributes.shown(state,isStale:isStale)?.date == dark)
        }
    }
    private func timeMark(_ title:String,symbol:String,_ date:Date,symbols:Bool)->some View {
        HStack(alignment:.firstTextBaseline,spacing:4) {
            if symbols { Image(systemName:symbol).accessibilityLabel(title) } else { Text(title) }
            Text(date,style:.time).monospacedDigit().foregroundStyle(colors.ink).lineLimit(1).fixedSize()
        }
    }
}

/// The stale face's body: the night's remaining times as clock times, two to a row, and sunrise
/// last (`FieldActivityAttributes.ending`). Times stay true however long the phone sleeps; none is called next.
/// Under the midnight sun, with no time left to give, it says the Sun stays up.
struct FieldActivitySchedule: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let colors: FieldActivityColors
    /// At most three marks and sunrise, so the face keeps the Lock Screen's height.
    static let shown=3
    var body: some View {
        let items=attributes.times(state,limit:Self.shown)
        let rows=stride(from:0,to:items.count,by:2).map { Array(items[$0..<min($0+2,items.count)]) }
        Group {
            if items.isEmpty { Text(attributes.allNight.line).foregroundStyle(colors.ink) }
            else {
                Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:4) {
                    ForEach(Array(rows.enumerated()),id:\.offset) { _,row in
                        GridRow {
                            ForEach(Array(row.enumerated()),id:\.offset) { _,item in
                                HStack(spacing:5) {
                                    Text(item.title).foregroundStyle(colors.muted).lineLimit(1).minimumScaleFactor(0.8)
                                    Text(item.date,style:.time).monospacedDigit().foregroundStyle(colors.ink).fixedSize()
                                }
                            }
                        }
                    }
                }
            }
        }.font(.system(.subheadline,design:.serif))
    }
}
/// "· PST" beside the park's name where its clock is not this iPhone's: the faces keep park time,
/// and this says whose once for all their clock times (`keepsOtherTime`). Never cut: the name gives
/// way first. VoiceOver hears it as the face's value (`spokenNote`).
struct FieldZoneMark: View {
    let attributes: FieldActivityAttributes
    let parkZone: TimeZone?
    /// The clock time it stands beside: the zone's short name then ("MST", or "MDT" before the clocks change).
    var at: Date?=nil
    /// "· PST" after a name; "PST" alone under a time.
    var dot=true
    var body: some View {
        if let zone=attributes.namedZone(parkZone) {
            let name=zone.shortName(at:at ?? attributes.dusk)
            Text(verbatim:dot ? "· \(name)" : name).fixedSize().accessibilityHidden(true)
        }
    }
}
extension FieldActivityAttributes {
    /// The zone the faces name: the park's (`parkZone` where set, else the attributes'), when its clock
    /// is not `device`'s at any time the faces give (dusk, a milestone, dawn), so a night on which
    /// one of the two clocks changes still says whose its later times are; nil when they agree all night.
    func namedZone(_ parkZone:TimeZone?,device:TimeZone = .current)->TimeZone? {
        let zone=parkZone ?? timeZone
        return ([dusk,dawn]+milestones.map(\.date)).contains { zone.keepsOtherTime(at:$0,device:device) } ? zone : nil
    }
    /// "Times in Pacific Time." where the faces name the park's zone; empty otherwise.
    func spokenNote(_ parkZone:TimeZone?)->Text { Text(verbatim:namedZone(parkZone)?.timesNote ?? "") }
}
extension EnvironmentValues {
    /// The park's zone, for the DEBUG review only: its nights are moved to the real clock in a stand-in
    /// zone (`shifted`), and the faces name the zone the moved night stands for. Nil everywhere else.
    @Entry var fieldParkZone:TimeZone?=nil
}
/// "Updated 7:44 PM. Open Nyx to refresh." A night planned on another day names that day.
struct FieldActivityUpdated: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    var body: some View {
        if let updated=state.updated {
            // The time closes its own sentence: "9:04 p.m." takes no second period.
            Text(Sentences.join([Sentences.end(String(localized:"Updated \(updated.formatted(Self.format(updated,dusk:attributes.dusk,zone:attributes.timeZone)))")),
                                 String(localized:"Open Nyx to refresh.")]))
        } else { Text("Open Nyx to refresh.") }
    }
    /// The time alone on the night's own day, else the weekday too ("Wed 3:12 PM"), in park time.
    static func format(_ updated:Date,dusk:Date,zone:TimeZone)->Date.FormatStyle {
        var style=dusk.timeIntervalSince(updated)<18*3600 ? Date.FormatStyle.dateTime.hour().minute() : Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute()
        style.timeZone=zone
        return style
    }
}

/// Apple Watch's Smart Stack and CarPlay (the small activity family): the milestone's symbol, one
/// large countdown, the park's short name. Nothing else, and red in night vision. Stale, it names
/// sunrise and its time, which stay true; under the midnight sun, that the Sun is up, with no time.
struct FieldActivitySmallView: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.fieldParkZone) private var parkZone
    var body: some View {
        let colors=FieldActivityColors(nightVision:state.nightVision,contrast:contrast)
        let mark=FieldActivityMark(attributes:attributes,state:state,isStale:isStale)
        VStack(alignment:.leading,spacing:2) {
            // The countdown's label names its milestone ("Moonrise, at 9:12 PM"), or says "Dawn" itself.
            // Hidden only then: an outer `accessibilityHidden(false)` would make the symbol heard again.
            let title=Label { Text(mark.title).lineLimit(1).minimumScaleFactor(0.7) } icon:{ Image(systemName:mark.symbol).accessibilityHidden(true) }
                .font(.caption.weight(.semibold)).foregroundStyle(colors.ink)
            if mark.namedByCountdown { title.accessibilityHidden(true) } else { title }
            Group {
                if let milestone=mark.milestone { FieldActivityTimer(mark:milestone,zone:attributes.timeZone) }
                else if let ending=mark.ending { if state.finished { Text("Dawn") } else { FieldActivityClock(date:ending.date) } }
            }
            .font(.system(.title2,design:.serif).weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            // Amber for a live countdown only; "Dawn" and sunrise's clock time are starlight, as their mark is.
            .foregroundStyle(mark.milestone == nil ? colors.ink : colors.accent)
            // The park's zone where a clock time stands for the countdown (sunrise, once stale).
            HStack(spacing:4) {
                Text(attributes.parkName).lineLimit(1)
                if let ending=mark.ending, mark.milestone == nil, !state.finished { FieldZoneMark(attributes:attributes,parkZone:parkZone,at:ending.date) }
            }.font(.caption2).foregroundStyle(colors.muted)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(.horizontal,10).padding(.vertical,8)
        .accessibilityElement(children:.combine)
        .accessibilityValue(mark.milestone == nil && mark.ending != nil && !state.finished ? attributes.spokenNote(parkZone) : Text(verbatim:""))
        .environment(\.timeZone,attributes.timeZone)
    }
}

/// Dusk to dawn as a line. The fill is a system timer, so it advances without updates; marks sit
/// at each milestone, and true darkness is the brighter stretch. All starlight: the night itself,
/// as the dial's night track draws it, never the score's amber.
struct FieldNightLine: View {
    let attributes: FieldActivityAttributes
    let colors: FieldActivityColors
    var body: some View {
        GeometryReader { proxy in
            let w=proxy.size.width
            ZStack(alignment:.leading) {
                if let start=attributes.darkStart, let end=attributes.darkEnd {
                    let a=attributes.fraction(start), b=attributes.fraction(end)
                    Capsule().fill(colors.track).frame(width:max(2,(b-a)*w),height:6).offset(x:a*w)
                }
                ProgressView(timerInterval:attributes.dusk...max(attributes.dusk,attributes.dawn),countsDown:false) { EmptyView() } currentValueLabel:{ EmptyView() }
                    .progressViewStyle(.linear).tint(colors.ink).frame(height:3)
                ForEach(attributes.milestones,id:\.date) { item in
                    Capsule().fill(colors.ink.opacity(0.8)).frame(width:1.5,height:12).offset(x:attributes.fraction(item.date)*w-0.75)
                }
            }.frame(maxHeight:.infinity)
        }.accessibilityHidden(true)
    }
}

/// What the Dynamic Island and the small family name: the milestone counted down to, sunrise when
/// only that is left or when the activity has gone stale, dawn once over. A night without a sunrise
/// names what it has (`FieldActivityAttributes.ending`, `allNight`).
struct FieldActivityMark {
    let milestone: FieldActivityAttributes.Milestone?
    /// The night's last moment, whose clock time stands where the countdown does; nil under the midnight sun, where nothing stands there.
    let ending: FieldActivityAttributes.Milestone?
    let finished: Bool
    private let allNight: (title: String, line: String, symbol: String)
    init(attributes:FieldActivityAttributes,state:FieldActivityAttributes.ContentState,isStale:Bool) {
        milestone=attributes.shown(state,isStale:isStale); finished=state.finished; ending=attributes.ending; allNight=attributes.allNight
    }
    var title: String { finished && ending != nil ? String(localized:"Dawn") : (milestone ?? ending)?.title ?? allNight.title }
    var symbol: String { (milestone ?? ending)?.symbol ?? allNight.symbol }
    /// True when the countdown beside the title already says it to VoiceOver: a milestone's timer is
    /// labelled with its name ("Moonrise, at 9:12 PM"), and "Dawn" is the time's own word. Sunrise's
    /// clock time ("at 6:40") does not name it, so the title is heard then.
    var namedByCountdown: Bool { milestone != nil || (finished && ending != nil) }
}
/// The Dynamic Island's compact and minimal faces, spoken as the moment they stand for. Beside a
/// countdown (the compact island) it is silent when the countdown names the moment, so VoiceOver
/// hears the name once. In starlight, as on the Lock Screen: amber is the countdown's.
struct FieldActivitySymbol: View {
    let mark: FieldActivityMark
    let nightVision: Bool
    /// The compact island's leading side, beside the countdown; the minimal face stands alone.
    let besideCountdown: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    init(attributes:FieldActivityAttributes,state:FieldActivityAttributes.ContentState,isStale:Bool,besideCountdown:Bool=false) {
        mark=FieldActivityMark(attributes:attributes,state:state,isStale:isStale); nightVision=state.nightVision; self.besideCountdown=besideCountdown
    }
    var body: some View {
        Image(systemName:mark.symbol)
            .foregroundStyle(FieldActivityColors(nightVision:nightVision,contrast:contrast).ink)
            .accessibilityLabel(mark.title)
            .accessibilityHidden(besideCountdown && mark.namedByCountdown)
    }
}
/// The countdown to the shown milestone; sunrise's clock time, marked as one, when only that is
/// left or once stale; nothing where no sunrise comes (the title says the Sun is up). In the compact island on iOS 27 it follows the system's width: hours when
/// there is room ("1:31:12"), minutes alone ("91:12") when the island is narrowed. iOS 26 caps the
/// compact island's width, which "1:31:12" fits at the caption size. The expanded island says
/// "in 1:31:12" where that fits whole, else the timer alone: never "dans 2:06…".
struct FieldActivityCountdown: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    /// Compact by default; the expanded island passes a larger face and a wider cap.
    var font: Font = .caption.weight(.semibold)
    var maxWidth: CGFloat = 56
    /// The compact island, which follows `isDynamicIslandLimitedInWidth` on iOS 27.
    var compact = true
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let colors=FieldActivityColors(nightVision:state.nightVision,contrast:contrast)
        Group {
            if compact, #available(iOS 27.0, *) {
                FieldActivityAdaptiveCountdown(attributes:attributes,state:state,isStale:isStale)
            } else {
                face().frame(maxWidth:maxWidth,alignment:.trailing)
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).multilineTextAlignment(.trailing)
        // Amber for a live countdown only, as on the small family.
        .font(font).foregroundStyle(attributes.shown(state,isStale:isStale) == nil ? colors.ink : colors.accent)
        .environment(\.timeZone,attributes.timeZone)
    }
    @ViewBuilder fileprivate func face(showsHours:Bool=true)->some View {
        if let mark=attributes.shown(state,isStale:isStale) {
            if compact { FieldActivityTimer(mark:mark,zone:attributes.timeZone,showsHours:showsHours) }
            else {
                // Both spoken alike: the timer's label names the moment and its clock time.
                ViewThatFits(in:.horizontal) {
                    FieldActivityTimer(mark:mark,zone:attributes.timeZone,showsHours:showsHours,wrapped:true)
                    FieldActivityTimer(mark:mark,zone:attributes.timeZone,showsHours:showsHours)
                }
            }
        }
        else if let ending=attributes.ending { if state.finished { Text("Dawn") } else { FieldActivityClock(date:ending.date) } }
    }
}
/// The expanded Dynamic Island's countdown. Where it gives sunrise's clock time instead (stale, or
/// only sunrise left), the park's zone sits under it when that clock is not this iPhone's, and
/// VoiceOver hears whose time it is.
struct FieldActivityExpandedCountdown: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.fieldParkZone) private var parkZone
    var body: some View {
        let ending=attributes.ending, clock=attributes.shown(state,isStale:isStale) == nil && ending != nil && !state.finished
        VStack(alignment:.trailing,spacing:2) {
            // A countdown keeps the milestone's name its room; sunrise's time, beside the shorter
            // "Sunrise", takes a little more, so a 12-hour time keeps its "AM" at the largest sizes.
            FieldActivityCountdown(attributes:attributes,state:state,isStale:isStale,font:.system(.title3,design:.serif),maxWidth:clock ? 124 : 110,compact:false)
            if clock {
                FieldZoneMark(attributes:attributes,parkZone:parkZone,at:ending?.date,dot:false)
                    .font(.caption2).foregroundStyle(FieldActivityColors(nightVision:state.nightVision,contrast:contrast).muted)
            }
        }
        .accessibilityElement(children:.combine)
        .accessibilityValue(clock ? attributes.spokenNote(parkZone) : Text(verbatim:""))
    }
}
/// The expanded island's milestone, in the faces' colours under Increase Contrast, as its countdown
/// is: the island's closure has no environment to read it from. One milestone for title, symbol and
/// countdown, so a stale activity never names one moment and times another.
struct FieldIslandTitle: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder var body: some View {
        let mark=FieldActivityMark(attributes:attributes,state:state,isStale:isStale)
        let title=Label { Text(mark.title).lineLimit(2).minimumScaleFactor(0.75) } icon:{ FieldActivitySymbol(attributes:attributes,state:state,isStale:isStale).accessibilityHidden(true) }
            .font(.system(.subheadline,design:.serif)).foregroundStyle(FieldActivityColors(nightVision:state.nightVision,contrast:contrast).ink)
        // Heard once: the countdown beside it names its moment ("Moonrise, at 9:12 PM"). Hidden only
        // then: an outer `accessibilityHidden(false)` would make the symbol heard again ("Sunrise, Sunrise").
        if mark.namedByCountdown { title.accessibilityHidden(true) } else { title }
    }
}
/// Before arrival, what decides whether to go, in the order every device uses (`AccessLine`): that the park closes
/// every night, then its closure or danger alert, each with its mark and its words in ink (only a closure's mark is
/// in the caution colour; amber is the score's and light's). One line wraps to `lines`; two take one each.
struct FieldActivityAccess: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let colors: FieldActivityColors
    var lines=1
    var body: some View {
        let access=Array(attributes.access(state).prefix(lines))
        // A grid, so the words of both start on one edge though their signs differ in width.
        Grid(alignment:.leadingFirstTextBaseline,horizontalSpacing:6,verticalSpacing:1) {
            ForEach(access,id:\.self) { line in
                GridRow {
                    Image(systemName:line.symbol).foregroundStyle(tone(line)).gridColumnAlignment(.center)
                    Text(access:line).foregroundStyle(colors.ink).lineLimit(access.count>1 ? 1 : lines)
                }
            }
        }
    }
    private func tone(_ line:AccessLine)->Color { if case .closure=line { colors.caution } else { colors.ink } }
}
/// The expanded island's bottom: the night's line, then the park and its score, or when Nyx last
/// updated it once stale. Heading out with a closure or a danger alert, as on the Lock Screen, that takes
/// the line's place: one line, cut if it must be, never dropped. In the same colours as the title.
struct FieldIslandBottom: View {
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let colors=FieldActivityColors(nightVision:state.nightVision,contrast:contrast)
        VStack(alignment:.leading,spacing:6) {
            let access=attributes.access(state)
            if !access.isEmpty, state.heading == true, !isStale, !state.finished {
                FieldActivityAccess(attributes:attributes,state:state,colors:colors)
                    .font(.caption2.weight(.medium))
                    .accessibilityElement(children:.ignore).accessibilityLabel(Sentences.join(access.map(\.spoken)))
            } else {
                FieldNightLine(attributes:attributes,colors:colors).frame(height:14)
            }
            if isStale && !state.finished {
                FieldActivityUpdated(attributes:attributes,state:state).font(.caption2).foregroundStyle(colors.muted)
            } else {
                // One line: the whole band when it fits, else its one word, never cut.
                ViewThatFits(in:.horizontal) {
                    Text("\(attributes.parkName) · \(attributes.scoreLine(state))").lineLimit(1)
                    Text("\(attributes.parkName) · \(attributes.scoreLine(state,short:true))").lineLimit(1)
                    Text("\(attributes.parkName) · \(attributes.scoreLine(state,short:true))").lineLimit(2).minimumScaleFactor(0.8)
                }.font(.caption2).foregroundStyle(colors.muted)
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel("\(attributes.parkName). \(attributes.spokenScore(state))")
            }
        }.environment(\.timeZone,attributes.timeZone)
    }
}
@available(iOS 27.0, *)
private struct FieldActivityAdaptiveCountdown: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited
    let attributes: FieldActivityAttributes
    let state: FieldActivityAttributes.ContentState
    let isStale: Bool
    var body: some View {
        FieldActivityCountdown(attributes:attributes,state:state,isStale:isStale).face(showsHours:!limited)
    }
}

/// The countdown on the Lock Screen and in the Dynamic Island: a system timer to the moment
/// ("34:36", "2:10:33"), which the system advances by itself between the app's updates and stops at
/// zero. It never reads as a clock time: "in 34:36" where there is room (the Lock Screen, the
/// expanded island), and where a face shows a clock time in its place, that time carries its own
/// mark (`FieldActivityClock`). Only the system's own timers: another process draws these faces and
/// cannot read a format style of Nyx's. VoiceOver hears the moment as a clock time in the park's
/// zone ("Moonrise, at 9:12 PM"), a fixed label that stays true while the timer runs and after it
/// stops. A label that follows the clock (a system format on the current date) is dropped when the
/// system archives the face, and VoiceOver then reads the timer's digits.
struct FieldActivityTimer: View {
    let mark: FieldActivityAttributes.Milestone
    /// The park's zone, the faces' clock (`FieldActivityAttributes.timeZone`).
    let zone: TimeZone
    /// False in the narrowed island: minutes alone ("91:12").
    var showsHours = true
    /// "in 34:36", where the face has room for the word.
    var wrapped = false
    var body: some View {
        // The start only bounds the count: no moment is counted down to from two days ahead.
        let timer=Text(timerInterval:mark.date.addingTimeInterval(-2*24*3600)...mark.date,countsDown:true,showsHours:showsHours)
        // An element of its own: the island reads a timer's own label as its digits.
        (wrapped ? Text("in \(timer)") : timer).accessibilityElement(children:.ignore).accessibilityLabel(Self.spoken(mark,zone:zone))
    }
    /// "Moonrise, at 9:12 PM": the milestone and its clock time in the park's zone.
    static func spoken(_ mark:FieldActivityAttributes.Milestone,zone:TimeZone,locale:Locale = .autoupdatingCurrent)->String {
        String(localized:"field.timer.spoken",defaultValue:"\(mark.title), at \(FieldActivityClock.time(mark.date,zone:zone,locale:locale))",
               comment:"VoiceOver label of the Live Activity's countdown: a milestone's name, then the clock time it comes at. No final period.")
    }
}
/// Sunrise's clock time where a countdown stands at other times (the Dynamic Island, the Smart
/// Stack), once only sunrise is left or the activity is stale. Marked as a clock time ("at 07:37",
/// "um 07:37") so it never reads as a countdown. Where the island has no room for the word, a clock
/// glyph marks it; where it has no room for that either, a 12-hour time keeps its "a.m." and drops
/// the glyph (the day period marks it as a clock time); only where even that does not fit does the
/// glyph come back with the time alone (the glyph and the sunrise symbol say what it is), shrunk.
/// Never a bare 24-hour time, which reads as a countdown ("6:40"), nor one cut to "6:40 a…".
/// VoiceOver hears the whole time in every form ("at 6:40 AM").
struct FieldActivityClock: View {
    let date: Date
    @Environment(\.timeZone) private var zone
    @Environment(\.locale) private var locale
    /// The face's own floor, where it lets text shrink further (the Smart Stack's 0.6).
    @Environment(\.minimumScaleFactor) private var scale
    var body: some View {
        let time=Self.time(date,zone:zone,locale:locale), narrow=Self.narrow(date,zone:zone,locale:locale)
        let at=String(localized:"field.clock.sunriseAt",defaultValue:"at \(time)",
                      comment:"Sunrise's clock time in the Live Activity's Dynamic Island and Smart Stack, beside the sunrise symbol, where a countdown stands at other times. Short; marks the time as a clock time.")
        ViewThatFits(in:.horizontal) {
            Text(at)
            stamped(time)
            if narrow != time { Text(time) }
            stamped(narrow).minimumScaleFactor(min(scale,0.7))
        }
        .accessibilityElement(children:.ignore).accessibilityLabel(at)
    }
    private func stamped(_ time:String)->some View {
        HStack(spacing:3) { Image(systemName:"clock").imageScale(.small).accessibilityHidden(true); Text(time) }
    }
    /// "7:37 AM", "07:37": a clock time as the faces' `Text(_:style: .time)` writes it.
    static func time(_ date:Date,zone:TimeZone,locale:Locale)->String {
        date.formatted(Date.FormatStyle(date:.omitted,time:.shortened,locale:locale,timeZone:zone))
    }
    /// `time` without its day period ("7:37" for "7:37 AM", "6:40" for "6:40 a.m."), for the glyph
    /// form at its narrowest. Cut from `time` itself, so the digits stay as the language writes them;
    /// a 24-hour time has none and is unchanged.
    static func narrow(_ date:Date,zone:TimeZone,locale:Locale)->String {
        var time=date.formatted(Date.FormatStyle(date:.omitted,time:.shortened,locale:locale,timeZone:zone).attributedStyle)
        for run in time.runs.reversed() where run.foundation.dateField == .amPM { time.removeSubrange(run.range) }
        return String(time.characters).trimmingCharacters(in:.whitespaces)
    }
}
// MARK: Field alarms

/// Where a field alarm's Live Activity stands: snoozing (counting down to the moment it rings
/// again), paused (the time left held until the snooze resumes) or ringing.
nonisolated struct FieldAlarmStatus: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case snoozing(fire: Date), paused(left: TimeInterval), ringing }
    let phase: Phase
    init(_ mode: AlarmPresentationState.Mode) {
        switch mode {
        case .countdown(let countdown): phase = .snoozing(fire: countdown.fireDate)
        case .paused(let paused): phase = .paused(left: max(0, paused.totalCountdownDuration-paused.previouslyElapsedDuration))
        case .alert: phase = .ringing
        @unknown default: phase = .ringing
        }
    }
    init(phase: Phase) { self.phase=phase }
    /// The time a paused snooze still has, in whole minutes rounded up ("6 min"), so it never reads as less than it is.
    static func left(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 1)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .up)))
    }
    /// What the alarm is doing in a word: AlarmKit's own titles where Nyx set them ("Snoozing"), else Nyx's.
    func word(countdownTitle: String?, pausedTitle: String?) -> String {
        switch phase {
        case .snoozing: countdownTitle ?? String(localized: "Snoozing")
        case .paused: pausedTitle ?? String(localized: "Snooze paused")
        case .ringing: String(localized: "Alarm")
        }
    }
    /// The line under the alarm's title: "Snoozing · Joshua Tree", "Snooze paused · Joshua Tree",
    /// the park alone while it rings. The park is left out when the `title` already names it ("True
    /// darkness at Joshua Tree", as every Nyx alarm's does), so a ringing alarm has no line at all.
    /// The time itself stands apart (`FieldAlarmClock`).
    func line(countdownTitle: String?, pausedTitle: String?, park: String?, title: String?=nil) -> String {
        let word: String?=phase == .ringing ? nil : self.word(countdownTitle: countdownTitle, pausedTitle: pausedTitle)
        let named=park.flatMap { park in title.map { $0.localizedStandardContains(park) } } ?? false
        return [word, named ? nil : park].compactMap { $0 }.joined(separator: " · ")
    }
    /// The same, from the alarm's presentation.
    func word(_ presentation: AlarmPresentation) -> String {
        word(countdownTitle: presentation.countdown.map { String(localized: $0.title) }, pausedTitle: presentation.paused.map { String(localized: $0.title) })
    }
    func line(_ presentation: AlarmPresentation, park: String?) -> String {
        line(countdownTitle: presentation.countdown.map { String(localized: $0.title) }, pausedTitle: presentation.paused.map { String(localized: $0.title) }, park: park,
             title: String(localized: presentation.alert.title))
    }
    var symbol: String {
        switch phase {
        case .snoozing: "zzz"
        case .paused: "pause.fill"
        case .ringing: "alarm"
        }
    }
}
/// The time on a field alarm's faces: the snooze counting down, the time a paused snooze still
/// has (held, with the pause glyph; "6 min" alone in the compact island), or the alarm glyph while it rings.
struct FieldAlarmClock: View {
    let status: FieldAlarmStatus
    var compact=false
    var body: some View {
        switch status.phase {
        case .snoozing(let fire): Text(timerInterval: Date.now...max(Date.now, fire), countsDown: true)
        case .paused(let left):
            HStack(spacing: 3) {
                Image(systemName: "pause.fill").imageScale(.small).accessibilityHidden(true)
                Text(compact ? FieldAlarmStatus.left(left) : String(localized: "\(FieldAlarmStatus.left(left)) left"))
            }
        case .ringing: Image(systemName: "alarm").accessibilityLabel("Alarm")
        }
    }
}
/// A field alarm's Live Activity on the Lock Screen, or its small family on Apple Watch's Smart
/// Stack and CarPlay. All in the red the alarm was set with (`FieldAlarms.tint`, from `NightLook`).
struct FieldAlarmFace: View {
    @Environment(\.activityFamily) private var family
    let attributes: AlarmAttributes<FieldAlarmMetadata>
    let state: AlarmPresentationState
    var body: some View {
        switch family {
        case .small: FieldAlarmSmallView(attributes: attributes, state: state)
        default: FieldAlarmLockView(attributes: attributes, state: state)
        }
    }
}
/// The Lock Screen: the alarm's title (which names the park), what it is doing, and the time.
struct FieldAlarmLockView: View {
    let attributes: AlarmAttributes<FieldAlarmMetadata>
    let state: AlarmPresentationState
    var body: some View {
        let status=FieldAlarmStatus(state.mode)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(attributes.presentation.alert.title).font(.system(.headline, design: .serif)).lineLimit(2).minimumScaleFactor(0.8)
                let line=status.line(attributes.presentation, park: attributes.metadata?.parkName)
                if !line.isEmpty { Text(line).font(.caption).lineLimit(2) }
            }
            Spacer(minLength: 8)
            FieldAlarmClock(status: status).font(.system(.title2, design: .serif)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing)
        }
        .foregroundStyle(attributes.tintColor).padding(16)
        .accessibilityElement(children: .combine)
    }
}
/// Apple Watch's Smart Stack and CarPlay: what the alarm is doing, one large time, its title.
struct FieldAlarmSmallView: View {
    let attributes: AlarmAttributes<FieldAlarmMetadata>
    let state: AlarmPresentationState
    var body: some View {
        let status=FieldAlarmStatus(state.mode)
        VStack(alignment: .leading, spacing: 2) {
            Label { Text(status.word(attributes.presentation)).lineLimit(1).minimumScaleFactor(0.7) }
                icon: { Image(systemName: status.symbol).accessibilityHidden(true) }
                .font(.caption.weight(.semibold))
            FieldAlarmClock(status: status).font(.system(.title2, design: .serif).weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(attributes.presentation.alert.title).font(.caption2).lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(attributes.tintColor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
extension FieldActivityAttributes {
    /// The same night moved in time, so a review screen's system timers count against a real clock.
    /// Its clock times stay the park's own: the night moves by whole minutes and the zone back by the
    /// same amount, so a capture taken at any hour reads "Sunset 5:47 PM", never the capture's hour.
    /// Nil on a night on which the park's clock changes: one fixed offset cannot give the times on
    /// both sides of the change, so the review keeps that night on its own dates.
    func shifted(by seconds:TimeInterval)->FieldActivityAttributes? {
        guard timeZone.secondsFromGMT(for:dusk) == timeZone.secondsFromGMT(for:dawn) else { return nil }
        let day=86400, half=43200, seconds=(seconds/60).rounded()*60
        let offset=timeZone.secondsFromGMT(for:dusk)-Int(seconds)
        let wrapped=((offset+half)%day+day)%day-half
        let zone=String(format:"GMT%@%02d%02d",wrapped<0 ? "-" : "+",abs(wrapped)/3600,abs(wrapped)%3600/60)
        return FieldActivityAttributes(parkID:parkID,parkName:parkName,score:score,band:band,dusk:dusk+seconds,dawn:dawn+seconds,darkStart:darkStart.map { $0+seconds },darkEnd:darkEnd.map { $0+seconds },
            milestones:milestones.map { Milestone(title:$0.title,date:$0.date+seconds,symbol:$0.symbol) },timeZoneID:zone,nightID:nightID,closure:closure,danger:danger,sun:sun)
    }
    /// A state carrying a later score, band, closure and danger alert, for previews and the review screen.
    static func rescored(_ state:ContentState,score:Int,band:String,closure:String?,danger:String?=nil,at:Date)->ContentState {
        var state=state
        state.scored=Scored(score:score,band:band,closure:closure,danger:danger,at:at)
        return state
    }
    /// A real-looking night for previews: dusk at 6:20 PM, darkness 7:45 PM to 5:30 AM.
    static var preview: FieldActivityAttributes {
        let dusk=Date(timeIntervalSince1970:1_797_210_000)
        func at(_ minutes:Double)->Date { dusk.addingTimeInterval(minutes*60) }
        return FieldActivityAttributes(parkID:"jotr",parkName:"Joshua Tree",score:94,band:"Pristine",dusk:dusk,dawn:at(760),darkStart:at(85),darkEnd:at(670),
            milestones:[.init(title:"True darkness",date:at(85),symbol:"moon.stars"),.init(title:"Moonset",date:at(170),symbol:"moonset"),
                        .init(title:"Geminids at their best",date:at(420),symbol:"sparkles"),.init(title:"Dawn twilight",date:at(670),symbol:"sun.horizon")],
            timeZoneID:"America/Los_Angeles",closure:"Keys View Road closed at night")
    }
}
#Preview("Lock Screen states") {
    let a=FieldActivityAttributes.preview
    ScrollView { VStack(spacing:12) {
        FieldActivityLockView(attributes:a,state:a.state(at:a.dusk.addingTimeInterval(-1200),nightVision:false,heading:true),isStale:false)
        FieldActivityLockView(attributes:a,state:FieldActivityAttributes.rescored(a.state(at:a.dusk.addingTimeInterval(-1200),nightVision:false,heading:true),
            score:71,band:"Good",closure:nil,at:a.dusk.addingTimeInterval(-3*24*3600)),isStale:false)
        // A danger alert, where no closure stands.
        FieldActivityLockView(attributes:a,state:FieldActivityAttributes.rescored(a.state(at:a.dusk.addingTimeInterval(-1200),nightVision:false,heading:true),
            score:94,band:"Pristine",closure:nil,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.",at:a.dusk.addingTimeInterval(-3600)),isStale:false)
        // A park that closes every night, with a closure too: one line each.
        FieldActivityLockView(attributes:{ var shut=a; shut.closesAtNight=true; return shut }(),state:a.state(at:a.dusk.addingTimeInterval(-1200),nightVision:false,heading:true),isStale:false)
        FieldActivityLockView(attributes:a,state:a.state(at:a.dusk.addingTimeInterval(3000),nightVision:false),isStale:false)
        FieldActivityLockView(attributes:a,state:a.state(at:a.dusk.addingTimeInterval(3000),nightVision:true),isStale:false)
        FieldActivityLockView(attributes:a,state:a.state(at:a.dusk.addingTimeInterval(3000),nightVision:false),isStale:true)
        FieldActivityLockView(attributes:a,state:a.state(at:a.dawn,nightVision:false),isStale:false)
        HStack { FieldActivitySmallView(attributes:a,state:a.state(at:a.dusk,nightVision:false),isStale:false); FieldActivitySmallView(attributes:a,state:a.state(at:a.dusk,nightVision:true),isStale:true) }.frame(height:84)
    }.background(Color.black).padding() }
}
/// Night vision under Increase Contrast: the expanded island's title, countdown, line and caption,
/// fresh and stale, and the compact island, all in the one brighter red.
#Preview("Island, red, Increase Contrast") {
    let a=FieldActivityAttributes.preview
    let state=FieldActivityAttributes.ContentState(next:a.milestones[1],nightVision:true)
    VStack(spacing:12) {
        ForEach([false,true],id:\.self) { stale in
            VStack(alignment:.leading,spacing:8) {
                HStack(alignment:.top) {
                    FieldIslandTitle(attributes:a,state:state,isStale:stale)
                    Spacer()
                    FieldActivityExpandedCountdown(attributes:a,state:state,isStale:stale)
                }
                FieldIslandBottom(attributes:a,state:state,isStale:stale)
            }.padding(.horizontal,22).padding(.vertical,16).background(Color.black,in:RoundedRectangle(cornerRadius:44))
        }
        HStack {
            FieldActivitySymbol(attributes:a,state:state,isStale:false)
            Spacer(minLength:40)
            FieldActivityCountdown(attributes:a,state:state,isStale:false)
        }.padding(.horizontal,14).frame(height:36).background(Color.black,in:Capsule())
    }
    .padding().environment(\._colorSchemeContrast,.increased)
}
/// A snoozing "wake me" alarm at Joshua Tree, as `FieldAlarms` sets one, for previews.
@available(iOS 26.1, *)
func previewFieldAlarm(red: NightTint = .standard) -> AlarmAttributes<FieldAlarmMetadata> {
    // Illustrative words through a variable, so a preview adds nothing to the String Catalog.
    let title=["True darkness","at Joshua Tree"].joined(separator:" ")
    let alert=AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), secondaryButton: AlarmButton(text: "Snooze", textColor: red.color, systemImageName: "zzz"), secondaryButtonBehavior: .countdown)
    return AlarmAttributes(presentation: AlarmPresentation(alert: alert, countdown: AlarmPresentation.Countdown(title: "Snoozing")),
                           metadata: FieldAlarmMetadata(parkName: "Joshua Tree", kind: "darkness"), tintColor: red.color)
}
#Preview("Field alarm states") {
    if #available(iOS 26.1, *) {
        let alarm=previewFieldAlarm(), brighter=previewFieldAlarm(red: .brighter), id=UUID(), now=Date.now
        let snoozing=AlarmPresentationState(alarmID: id, mode: .countdown(.init(totalCountdownDuration: 540, previouslyElapsedDuration: 0, startDate: now, fireDate: now.addingTimeInterval(540))))
        let paused=AlarmPresentationState(alarmID: id, mode: .paused(.init(totalCountdownDuration: 540, previouslyElapsedDuration: 170)))
        let ringing=AlarmPresentationState(alarmID: id, mode: .alert(.init(time: .init(hour: 19, minute: 42))))
        ScrollView { VStack(spacing: 12) {
            // Snoozing, paused and ringing on the Lock Screen; the brighter red (by choice or Increase Contrast).
            ForEach([snoozing, paused, ringing], id: \.self) { FieldAlarmLockView(attributes: alarm, state: $0) }
            FieldAlarmLockView(attributes: brighter, state: paused)
            // The small family: Apple Watch's Smart Stack and CarPlay.
            HStack { ForEach([snoozing, paused, ringing], id: \.self) { FieldAlarmSmallView(attributes: alarm, state: $0) } }.frame(height: 84)
        }.background(Color.black).padding() }
    } else {
        Text(verbatim: "Field alarms need iOS 26.1.")
    }
}
#endif
