import AppIntents
import WidgetKit

/// Shared by the app and the widget extension's Control Center control. Kept apart from the
/// Siri shortcuts so the extension never registers a second copy of them. A Live Activity intent:
/// the system performs it in Nyx's own process, launched in the background without opening Nyx,
/// so a followed night's Live Activity and the watch turn with the switch (`NightVisionFollowers`).
struct NightVisionIntent:SetValueIntent,LiveActivityIntent {
    static let title:LocalizedStringResource="Set night vision"
    @Parameter(title:"Night vision") var value:Bool
    init() {}
    init(value:Bool) { self.value=value }
    func perform() async throws -> some IntentResult {
        await NightVisionFollowers.set(value)
        return .result()
    }
}

/// What else turns with night vision when the switch is flipped away from Nyx's windows (Control
/// Center): set by the app once it has its model; nil in the widget extension, which reaches
/// neither the Live Activity nor the watch.
enum NightVisionFollowers {
    static var changed:(@MainActor (Bool) async -> Void)?
    /// Sets night vision (`write`), reloads the widgets and controls, and tells the followers. False when
    /// there were none to tell (the app's hook is not set).
    @discardableResult static func set(_ value:Bool,byHand:Bool=true) async -> Bool {
        write(value,byHand:byHand)
        guard let changed else { return false }
        await changed(value)
        return true
    }
    /// The switch and what draws from it outside Nyx's windows: the widgets and controls. A turn by
    /// hand, under At dusk, holds until the next dusk or dawn. Not one by hand: field mode and an
    /// alarm's "Open sky", which hold red only while they last and put back what they found
    /// (`NightVisionDusk.redHeldElsewhere` keeps At dusk off them meanwhile).
    static func write(_ value:Bool,byHand:Bool,defaults:UserDefaults=SharedSettings.defaults) {
        if byHand { NightVisionMode.turnedByHand(value,defaults) }
        defaults.set(value,forKey:NightLook.nightVisionKey)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}

/// Night vision's choice on iPhone and iPad: Off, On, or At dusk (red from civil dusk to civil dawn
/// at the starting point, `NightVisionDusk`). "nightVision" stays the state every surface reads
/// (widgets, Control Center, the Live Activity, the watch's Match iPhone); At dusk is one key beside
/// it, so Off and On are simply that switch and nothing downstream changes. Here, not in the app,
/// because Control Center's intent is compiled into the widget extension too.
nonisolated enum NightVisionMode: String, CaseIterable, Identifiable, Sendable {
    case off, on, dusk
    static let atDuskKey="nightVisionAtDusk"
    /// When the switch was last turned by hand under At dusk (seconds since 1970): the turn holds
    /// until the first dusk or dawn after it, then At dusk takes over again.
    static let heldKey="nightVisionHeldAt"
    var id:String { rawValue }
    var title:LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .on: "On"
        case .dusk: "At dusk"
        }
    }
    static func current(_ defaults:UserDefaults=SharedSettings.defaults)->NightVisionMode {
        defaults.bool(forKey:atDuskKey) ? .dusk : defaults.bool(forKey:NightLook.nightVisionKey) ? .on : .off
    }
    static func heldAt(_ defaults:UserDefaults=SharedSettings.defaults)->Date? {
        (defaults.object(forKey:heldKey) as? Double).map(Date.init(timeIntervalSince1970:))
    }
    /// The toolbar switch, Control Center, Siri, Assistive Access: under At dusk the turn is noted, so
    /// the next look at the Sun keeps it rather than undoing it. Off and On need nothing. What field mode
    /// kept to put back is let go (`FieldPrior`), and a Stargazing Focus puts back this choice: the person has chosen since.
    static func turnedByHand(_ value:Bool,_ defaults:UserDefaults=SharedSettings.defaults,now:Date = .now) {
        FieldPrior.drop(defaults)
        StargazingFocus.chosen(value,defaults)
        if defaults.bool(forKey:atDuskKey) { defaults.set(now.timeIntervalSince1970,forKey:heldKey) }
    }
}

/// Night vision as the person had it before field mode, or an alarm's "Open sky" on the way there, turned it
/// on: the one place it is kept. On this iPhone rather than in the session, because iOS may close Nyx in a
/// pocket with field mode open. It stands until that night is over and is then put back
/// (`NightVisionDusk.settle`): not sooner, since a screen that stops being red at 1 AM undoes an hour of dark
/// adaptation; but before that night's sunset there is no adaptation to lose. Leaving field mode puts it back at once, and a turn by hand lets it go.
nonisolated enum FieldPrior {
    static let key="fieldPriorNightVision"
    /// A tap on "Open sky" with no field mode after it yet counts this long (a cold launch from the alarm
    /// takes a moment), then is forgotten.
    static let lifetime:TimeInterval=300
    struct Kept:Equatable {
        let on:Bool
        let at:Date
        /// That night's sunset, before which nothing is held; nil where the Sun has been down all day.
        var from:Date?=nil
        /// When that night is over; nil until field mode has begun.
        let until:Date?
    }
    static func kept(_ defaults:UserDefaults=SharedSettings.defaults)->Kept? {
        guard let saved=defaults.dictionary(forKey:key), let on=saved["on"] as? Bool, let at=saved["at"] as? Double else { return nil }
        return Kept(on:on,at:Date(timeIntervalSince1970:at),from:(saved["from"] as? Double).map(Date.init(timeIntervalSince1970:)),until:(saved["until"] as? Double).map(Date.init(timeIntervalSince1970:)))
    }
    static func keep(_ kept:Kept,_ defaults:UserDefaults=SharedSettings.defaults) {
        var saved:[String:Any]=["on":kept.on,"at":kept.at.timeIntervalSince1970]
        saved["from"]=kept.from?.timeIntervalSince1970
        saved["until"]=kept.until?.timeIntervalSince1970
        defaults.set(saved,forKey:key)
    }
    static func drop(_ defaults:UserDefaults=SharedSettings.defaults) { defaults.removeObject(forKey:key) }
    /// The value field mode takes over: any kept by a session, or by a tap just now.
    static func standing(now:Date,_ defaults:UserDefaults=SharedSettings.defaults)->Kept? {
        kept(defaults).flatMap { $0.until != nil || abs(now.timeIntervalSince($0.at))<lifetime ? $0 : nil }
    }
    /// A value is kept for a night that is not over, or by a tap just now.
    static func stands(now:Date = .now,_ defaults:UserDefaults=SharedSettings.defaults)->Bool {
        standing(now:now,defaults).map { $0.until.map { now<$0 } ?? true } ?? false
    }
    /// Night vision stays red for field mode's sake: a tap just now, or a session's night still running, from its sunset.
    static func holds(now:Date = .now,_ defaults:UserDefaults=SharedSettings.defaults)->Bool {
        stands(now:now,defaults) && kept(defaults)?.from.map { now>=$0 } ?? true
    }
    /// On the way out of field mode: what to put back, once. Nil where the person has turned the switch since.
    static func take(_ defaults:UserDefaults=SharedSettings.defaults)->Bool? {
        defer { drop(defaults) }
        return kept(defaults)?.on
    }
    /// The same where iOS let Nyx's window go behind other apps (`away`): as if Nyx itself had been closed, the
    /// night's red stays until `due`.
    static func leave(away:Bool,now:Date = .now,_ defaults:UserDefaults=SharedSettings.defaults)->Bool? {
        away && holds(now:now,defaults) ? nil : take(defaults)
    }
    /// What a session that never ended its own way left to put back, once its night is over or before its sunset.
    static func due(now:Date,_ defaults:UserDefaults=SharedSettings.defaults)->Bool? {
        guard let kept=kept(defaults), let until=kept.until, now>=until || kept.from.map({ now<$0 }) ?? false else { return nil }
        return take(defaults)
    }
}

/// What the Stargazing Focus changed, kept in shared defaults so it can be undone exactly.
nonisolated enum StargazingFocus {
    static let activeKey="stargazingFocus"
    static let offerKey="stargazingFocusOffersField"
    static let holdKey="stargazingFocusNightVision"
    static let priorKey="stargazingFocusPriorNightVision"
    /// The person turned the Focus's red off by hand: the Focus no longer holds it, for as long as it is on.
    static let turnedOffKey="stargazingFocusTurnedOff"
    /// Both off is the system saying no Stargazing Focus is on (its defaults), so whatever was
    /// changed is put back. Night vision's prior value is kept from the moment the Focus first
    /// turned it on, and restored when the Focus stops holding it.
    /// Under field mode's red the person's own value is field mode's to say (`FieldPrior`), and a Focus that
    /// ends then leaves the red to it.
    static func apply(nightVision: Bool, offerField: Bool, defaults: UserDefaults = SharedSettings.defaults, now: Date = .now) {
        let active=nightVision || offerField
        if nightVision && !defaults.bool(forKey:holdKey) {
            defaults.set(FieldPrior.standing(now:now,defaults)?.on ?? defaults.bool(forKey:NightLook.nightVisionKey),forKey:priorKey)
            defaults.set(true,forKey:NightLook.nightVisionKey)
        } else if !nightVision && defaults.bool(forKey:holdKey) {
            // Put it back only if it is still as the Focus left it (on); a person who turned it off meanwhile keeps it off.
            if defaults.bool(forKey:NightLook.nightVisionKey), defaults.object(forKey:priorKey) != nil, !FieldPrior.stands(now:now,defaults) { defaults.set(defaults.bool(forKey:priorKey),forKey:NightLook.nightVisionKey) }
            defaults.removeObject(forKey:priorKey)
            defaults.removeObject(forKey:turnedOffKey)
        }
        defaults.set(nightVision,forKey:holdKey)
        defaults.set(active,forKey:activeKey)
        defaults.set(offerField,forKey:offerKey)
        if !active { for key in [activeKey,offerKey,holdKey,priorKey,turnedOffKey] { defaults.removeObject(forKey:key) } }
    }
    /// True while the Focus is on and asked Nyx to offer field mode.
    static func offersField(_ defaults: UserDefaults = SharedSettings.defaults) -> Bool { defaults.bool(forKey:activeKey) && defaults.bool(forKey:offerKey) }
    /// Night vision chosen by hand while the Focus holds it: what the person has after the Focus, too. Off lets
    /// the red go at once; At dusk (`letsGo` false) only says what the Sun wants now.
    static func chosen(_ value: Bool, letsGo: Bool = true, _ defaults: UserDefaults = SharedSettings.defaults) {
        guard defaults.bool(forKey:holdKey) else { return }
        defaults.set(value,forKey:priorKey)
        defaults.set(letsGo && !value,forKey:turnedOffKey)
    }
    /// True while the Focus holds night vision on, so leaving field mode keeps it. Not once the person has turned it off.
    static func holdsNightVision(_ defaults: UserDefaults = SharedSettings.defaults) -> Bool { defaults.bool(forKey:holdKey) && !defaults.bool(forKey:turnedOffKey) }
}
