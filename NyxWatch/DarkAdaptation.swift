import SwiftUI
import UserNotifications

/// Field mode on the wrist: red only, black everywhere. A 30-minute dark-adaptation clock the
/// wearer starts (a tap, or Double Tap), with wrist taps at 25 and 30 minutes, and below it the
/// next moment of the night. The why lives behind the info button, not on the screen.
struct DarkAdaptationView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    /// Nil when Siri, the Action button or the control starts the clock before any place is chosen:
    /// the clock and its reminders, with no moments under it.
    let park: Park?
    /// The sheet over the clock: Nyx's line before the system asks to tap the wrist (the first Start,
    /// or a request from Siri, the Action button or the control), or the info. One at a time, so a
    /// request that comes while the info is up replaces it rather than fail to open.
    private enum Sheet: String, Identifiable { case explainer, info; var id: String { rawValue } }
    @State private var sheet: Sheet? = WatchDebug.showsInfo ? .info : nil
    @State private var permission: UNAuthorizationStatus?
    /// The page's room between its bars, and the words' height above the ring: the ring takes what is left.
    @State private var room: CGFloat = 200
    @State private var words: CGFloat = 0
    /// The words' height with the moment's clock time, measured apart from what shows, so leaving the
    /// time out never changes the measure that decided it.
    @State private var whole: CGFloat = 0
    /// Always red; under Increase Contrast or by the iPhone's choice the brighter red, as everywhere in Nyx (`NyxPalette.red`).
    private var palette: NyxPalette {
        NyxPalette(nightVision: true, highContrast: contrast == .increased, brighterRed: store.context?.brighterRed ?? false, boldText: legibility == .bold)
    }
    var body: some View {
        // Its own stack, filtered as a whole: the system's close button would otherwise be the one
        // white thing on the screen. A dark, red-glyphed Done replaces it.
        NavigationStack {
            content.modifier(WatchDebug.AlwaysOn()).modifier(WatchDebug.ScrollEnd())
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Label("Done", systemImage: "xmark") }.tint(palette.toolbarTint)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { sheet = .info } label: { Label("About dark adaptation", systemImage: "info") }.tint(palette.toolbarTint)
                    }
                    // Start and Stop sit in the bottom bar, so the ring and the next moment share one screen.
                    ToolbarItemGroup(placement: .bottomBar) {
                        Spacer()
                        control
                        Spacer()
                    }
                }
                .sheet(item: $sheet) { sheet in
                    switch sheet {
                    case .explainer:
                        // From a request the clock already runs: Continue adds its reminders.
                        AdaptationExplainer {
                            if store.adaptation == nil { start() } else { Task { permission = await store.remindAdaptation() } }
                        }
                        .environment(\.nyx, palette).modifier(WatchDebug.TypeSize())
                    case .info: AdaptationInfo(permission: permission).environment(\.nyx, palette).modifier(WatchDebug.TypeSize())
                    }
                }
        }
        // The scroll indicator is system chrome outside the red filter: a white bar at night. A
        // presentation's indicator follows the view that presents it, so this one hides the info
        // sheet's, and the root that opens this cover hides the cover's (`AdaptationRequests`).
        .scrollIndicators(.never)
        .foregroundStyle(palette.ink)
        .tint(palette.ink)
        .environment(\.nyx, palette)
        .modifier(NightVisionFilter(enabled: true, red: palette.red))
        .background(Color.black)
        .modifier(WatchDebug.TypeSize())
        .task {
            if let debug = WatchDebug.reminderPermission { permission = debug } else { permission = await AdaptationReminders.status() }
        }
        .onChange(of: store.reminderStatus) { _, status in if let status { permission = status } }
        .onAppear {
            store.reloadSettings()
            explainIfAsked()
        }
        // A request from Siri, the Action button or the control while this screen is up (`WatchStore.openAdaptation`).
        .onChange(of: store.adaptationCover?.explainsFirst) { explainIfAsked() }
    }
    /// Opened by a request with the clock running and the reminders' permission undecided: Nyx's line
    /// about the wrist taps comes up first, once per request, and Continue schedules them.
    private func explainIfAsked() {
        guard store.adaptationCover?.explainsFirst == true else { return }
        store.adaptationCover?.explainsFirst = false
        if store.adaptation != nil { sheet = .explainer }
    }
    /// The ring's side: 112 pt where it fits, else what the room under the words leaves, counting the
    /// open bottom of the ring (about a fifth of its side, below "minutes") as free to sit over the bar.
    nonisolated static func ring(room: CGFloat, words: CGFloat, floor: CGFloat = 80) -> CGFloat { min(112, max(floor, (room-words-4)/0.82)) }
    /// Whether the words leave too little room for an 80 pt ring above the button (French or German
    /// on 40 mm, the large sizes). At the accessibility sizes the ring then comes first, sized to the
    /// room alone, and the words follow below it. At the standard sizes the next moment stays on the
    /// first screen: its clock time gives way (VoiceOver keeps it), then the ring, down to 64 pt; where
    /// even that does not fit (a three-line countdown), the ring starts past the button, never under it,
    /// and a running clock's minutes stay above the button in words (`AdaptationMinutes`).
    nonisolated static func crowded(room: CGFloat, words: CGFloat) -> Bool { words+4+80*0.82 > room }
    /// Whether a 64 pt ring would not fit between the words and the button, so it starts past the button.
    nonisolated static func ringBelow(room: CGFloat, words: CGFloat) -> Bool { (room-words-4)/0.82 < 64 }
    private var content: some View {
        // Minutes counted from the moment the clock started, not from the wall clock's minute.
        TimelineView(.periodic(from: store.adaptation?.start ?? .now, by: 60)) { timeline in
            let now = timeline.date
            let clock = store.adaptation
            // The night's moments at the app's minute (`-nyx-watch-shift` moves it in DEBUG, so a cover
            // before dawn can be reviewed by day); the clock keeps the real one.
            let moment = now.addingTimeInterval(WatchDebug.clockShift)
            let night = park.map { store.tonight($0, at: moment) }
            let next = night.flatMap { NightMilestone.next(after: moment, in: $0.sky) }
            ScrollView {
                // Words above the ring, and the ring as large as the room left above the bottom bar's button
                // (112 pt where it fits): on a 40 mm watch two lines of words pushed a 112 pt ring's "minutes" under it.
                // Where even the smallest ring would not fit under the words (`crowded`), at the accessibility
                // sizes it leads and they scroll below it; at the standard sizes the words keep the first screen.
                // The size is read inside the cover, where the debug text sizes apply too.
                TypeSizeReader { typeSize in
                    let crowded = Self.crowded(room: room, words: whole)
                    let first = crowded && typeSize.isAccessibilitySize
                    VStack(spacing: 4) {
                        if first { AdaptationRing(clock: clock, now: now).frame(maxWidth: Self.ring(room: room, words: 0)) }
                        Group {
                            if let night, let next {
                                NextInDark(night: night, next: next, now: moment, showsTime: !crowded || first)
                                    .frame(maxWidth: .infinity)
                                    .background {
                                        NextInDark(night: night, next: next, now: moment).hidden()
                                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
                                    }
                            } else {
                                Group {
                                    if park == nil { Text("Choose a place in Nyx.") } else { Text("Nothing more tonight") }
                                }
                                .font(.footnote).foregroundStyle(palette.muted).nonEssential()
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
                        // Below the ring, the words start past the bottom bar (about 40 pt below the room) and
                        // its button, never under it: on 49 mm the room reaches further below the ring.
                        .padding(.top, first ? max(0, room+40-Self.ring(room: room, words: 0)-4) : 0)
                        if !first {
                            let below = Self.ringBelow(room: room, words: words)
                            // The ring past the button (French or German on 40 mm, the large sizes): a running
                            // clock's minutes stay on the first screen, above the button. Not in the words'
                            // measure, so the layout never changes because they show; the ring speaks them.
                            if below, let clock { AdaptationMinutes(clock: clock, now: now) }
                            AdaptationRing(clock: clock, now: now).frame(maxWidth: Self.ring(room: room, words: below ? 0 : words, floor: 64))
                                .padding(.top, below ? max(0, room+40-words-4) : 0)
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                // At large text sizes the page scrolls; this keeps its end clear of the button.
                .padding(.bottom, 30)
            }
            // The height between the top bar and the bottom bar: the scroll view's frame sits inside both.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            // Without permission for reminders, the taps come from the screen while it is up: at 25
            // minutes, and the success tap at 30.
            .sensoryFeedback(trigger: clock?.remindersReached(at: now) ?? 0) { old, new in
                guard new > old, !AdaptationReminders.allowed(permission) else { return nil }
                return new < AdaptationClock.reminderMinutes.count ? .start : .success
            }
            .modifier(MilestoneTap(park: park, next: next, active: true))
        }
    }
    @ViewBuilder private var control: some View {
        if store.adaptation != nil {
            Button(role: .destructive) { store.stopAdaptation() } label: { Label("Stop", systemImage: "stop.fill") }
                .tint(palette.toolbarTint)
                .accessibilityHint("Resets the clock and cancels the reminders.")
        } else {
            // The first time, a line first says why the system will ask (in the page it pushed the ring
            // under this button on a 40 mm watch); after that Start starts at once.
            Button { if permission == .notDetermined { sheet = .explainer } else { start() } } label: { Label("Start", systemImage: "play.fill") }
                .tint(palette.toolbarTint)
                .handGestureShortcut(.primaryAction)
                .accessibilityHint("Starts a 30-minute dark-adaptation clock.")
        }
    }
    private func start() {
        // The clock starts at once; the answer (after the system's question, the first time)
        // decides whether the screen taps the wrist itself at 30 minutes or leaves it to the reminder.
        Task { permission = await store.startAdaptation() }
    }
}

/// The next moment of the night, under the clock: what the eyes are adapting for.
private struct NextInDark: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let night: Night
    let next: NightMilestone
    let now: Date
    /// False where the room is short at the standard sizes: the countdown alone, its clock time spoken.
    var showsTime = true
    var body: some View {
        let time = Text("at \(night.park.zonedTime(next.date))")
        VStack(spacing: 0) {
            Countdown(next: next, now: now, wraps: typeSize.isAccessibilitySize).font(.system(.subheadline, design: .serif))
            if showsTime { time.font(.caption2).foregroundStyle(palette.muted).nonEssential() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityValue(showsTime ? Text(verbatim: "") : time)
    }
}

/// The text size where its content is drawn, for a decision made above a view that reads it.
private struct TypeSizeReader<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: (DynamicTypeSize) -> Content
    var body: some View { content(typeSize) }
}

/// A running clock's minutes as words, above the button, where the ring sits past it.
private struct AdaptationMinutes: View {
    @Environment(\.nyx) private var palette
    let clock: AdaptationClock
    let now: Date
    var body: some View {
        Group {
            if clock.isAdapted(at: now) { Text("Adapted") } else { Text("\(clock.elapsedMinutes(at: now)) of 30 min") }
        }
        .font(.system(.caption, design: .serif)).monospacedDigit().foregroundStyle(palette.ink)
        .fixedSize(horizontal: false, vertical: true)
        // The ring below says the same to VoiceOver.
        .accessibilityHidden(true)
    }
}

/// The adaptation clock as the gauge's arc: open at the bottom, a tick every five minutes, the
/// leading star where the minutes have reached, the minutes in the middle. The arc springs to each
/// new minute (still under Reduce Motion); wrist down it drops its glow and keeps the minutes.
struct AdaptationRing: View {
    @Environment(\.nyx) private var palette
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let clock: AdaptationClock?
    let now: Date
    @State private var shown = 0.0
    var body: some View {
        let progress = clock?.progress(at: now) ?? 0
        let minutes = clock?.elapsedMinutes(at: now) ?? 0
        let adapted = clock?.isAdapted(at: now) ?? false
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                RingArc(value: shown, dimmed: dimmed, palette: palette)
                VStack(spacing: -side*0.02) {
                    Text(clock == nil ? AdaptationClock.minutes : minutes, format: .number)
                        .font(.system(size: side*0.36, weight: .light, design: .serif)).monospacedDigit()
                        .foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.5)
                    Group {
                        if adapted { Text("adapted") } else if clock == nil { Text("minutes") } else { Text("of 30 min") }
                    }
                    .font(.system(size: max(10, side*0.11), design: .serif)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .padding(.horizontal, side*0.16).offset(y: -side*0.03)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dark adaptation")
        .accessibilityValue(clock == nil ? String(localized: "Not started") : adapted ? String(localized: "Adapted, 30 minutes") : String(localized: "\(minutes) of about 30 minutes"))
        .task(id: progress) {
            withAnimation(reduceMotion || dimmed ? nil : NyxMotion.spring) { shown = progress }
        }
    }
}

private struct RingArc: View, Animatable {
    var value: Double
    var animatableData: Double { get { value } set { value = newValue } }
    let dimmed: Bool
    let palette: NyxPalette
    var body: some View {
        Canvas { context, size in
            // Inset and ticks in proportion to the 112 pt ring, so a smaller ring keeps them off the numeral.
            let k = min(size.width, size.height)/112
            let center = CGPoint(x: size.width/2, y: size.height/2), radius = min(size.width, size.height)/2 - 10*k
            let start = 140.0, sweep = 260.0
            var track = Path()
            track.addArc(center: center, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start+sweep), clockwise: false)
            context.stroke(track, with: .color(palette.line), style: StrokeStyle(lineWidth: 2*palette.stroke, lineCap: .round))
            for tick in 0...6 {
                let a = (start + Double(tick)*sweep/6) * .pi/180
                var line = Path()
                line.move(to: CGPoint(x: center.x+cos(a)*(radius-5*k), y: center.y+sin(a)*(radius-5*k)))
                line.addLine(to: CGPoint(x: center.x+cos(a)*(radius-10*k), y: center.y+sin(a)*(radius-10*k)))
                // A passed tick in full ink, brighter than one still to come (`line`): meaning, so never dimmer
                // than a graphic may be through night vision's red (70% measured 2.88:1 for protan eyes).
                context.stroke(line, with: .color(Double(tick)/6 <= value ? palette.ink : palette.line), lineWidth: palette.stroke)
            }
            guard value > 0.002 else { return }
            let tip = start + sweep*min(1, value)
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: .degrees(start), endAngle: .degrees(tip), clockwise: false)
            if !dimmed {
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: 4))
                    glow.stroke(arc, with: .color(palette.ink.opacity(0.35)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                }
            }
            context.stroke(arc, with: .color(palette.ink), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            let point = CGPoint(x: center.x+cos(tip * .pi/180)*radius, y: center.y+sin(tip * .pi/180)*radius)
            context.fill(Path(ellipseIn: CGRect(x: point.x-2.8, y: point.y-2.8, width: 5.6, height: 5.6)), with: .color(palette.ink))
        }
        .accessibilityHidden(true)
    }
}

/// Nyx's line before the system asks to tap the wrist, in the cover's red: a system alert drew it
/// white on grey over the red screen. Continue goes on to the system's question; the close button
/// (or a swipe) leaves the reminders unasked. Filtered and dark as `AdaptationInfo`.
private struct AdaptationExplainer: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dismiss) private var dismiss
    let proceed: () -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    Text("Nyx will ask to tap your wrist at 25 and 30 minutes.").font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Continue") { dismiss(); proceed() }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .modifier(WatchDebug.ScrollEnd())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Cancel", systemImage: "xmark") }.tint(palette.toolbarTint)
                }
            }
            .containerBackground(Color.black, for: .navigation)
        }
        .scrollIndicators(.never)
        .foregroundStyle(palette.ink)
        .tint(palette.ink)
        .modifier(NightVisionFilter(enabled: true, red: palette.red))
        .background(Color.black)
    }
}

/// Why the clock exists, in a sheet so the field screen stays one glance. Like the cover, its own
/// stack filtered as a whole, with a dark Done in place of the system's white close button and a
/// black container, so nothing on it is brighter than the red.
private struct AdaptationInfo: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dismiss) private var dismiss
    /// The reminders' permission: unless notifications are allowed, the taps come only from the open screen.
    var permission: UNAuthorizationStatus?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dark adaptation").font(.system(.headline, design: .serif)).accessibilityAddTraits(.isHeader)
                    Text("Eyes take 20 to 30 minutes to adapt to the dark. A bright screen or a white light resets them.")
                    Group {
                        // Only reminders it may schedule tap with the screen off; until notifications are
                        // allowed (or while the answer is unknown), the taps come from the open screen.
                        if AdaptationReminders.allowed(permission) {
                            Text("Red light only. Nyx taps your wrist at 25 and 30 minutes, even with the screen off.")
                        } else if permission == .denied {
                            Text("Red light only. Notifications for Nyx are off, so Nyx taps your wrist at 25 and 30 minutes only while it is on screen.")
                        } else {
                            Text("Red light only. Nyx taps your wrist at 25 and 30 minutes while it is on screen.")
                        }
                    }
                    .foregroundStyle(palette.muted)
                    // watchOS returns to the watch face two minutes after the wrist drops, by default.
                    Text("To keep Nyx on screen between glances, open Settings › General › Return to Clock › Nyx and choose After 1 hour.")
                        .foregroundStyle(palette.muted)
                }
                .font(.footnote).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scenePadding(.horizontal)
            }
            .modifier(WatchDebug.ScrollEnd())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Done", systemImage: "xmark") }.tint(palette.toolbarTint)
                }
            }
            .containerBackground(Color.black, for: .navigation)
        }
        // No white scroll indicator on the red screen (set again for any sheet this one presents).
        .scrollIndicators(.never)
        .foregroundStyle(palette.ink)
        .tint(palette.ink)
        .modifier(NightVisionFilter(enabled: true, red: palette.red))
        .background(Color.black)
    }
}

/// Wrist taps at 25 and 30 minutes of dark adaptation, as local notifications so they arrive with
/// the screen off or another app up. Permission is asked the first time the clock starts.
enum AdaptationReminders {
    static let prefix = "nyx.adaptation."
    private static var identifiers: [String] { AdaptationClock.reminderMinutes.map { prefix + String($0) } }
    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
    /// Whether reminders can tap the wrist.
    static func allowed(_ status: UNAuthorizationStatus?) -> Bool { status == .authorized || status == .provisional }
    /// Schedules the two reminders, asking for permission the first time, and returns the answer.
    @discardableResult static func schedule(_ clock: AdaptationClock, now: Date) async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        var status = await status()
        if status == .notDetermined {
            status = (try? await center.requestAuthorization(options: [.alert, .sound])) == true ? .authorized : .denied
        }
        // Stopped while the question was up: nothing to remind.
        guard allowed(status), WatchSky.adaptationStart == clock.start else { return status }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        for reminder in clock.reminders(after: .now) {
            let content = UNMutableNotificationContent()
            if reminder.minutes < AdaptationClock.minutes {
                content.title = String(localized: "Nearly adapted")
                content.body = String(localized: "Five more minutes for full dark adaptation. Keep the screen red.")
            } else {
                content.title = String(localized: "About 30 minutes")
                content.body = String(localized: "Your eyes should be adapted. Keep the screen red.")
            }
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.date.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + String(reminder.minutes), content: content, trigger: trigger))
        }
        return status
    }
    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

/// With Nyx on screen a reminder is a tap and a line in Notification Center, never a bright
/// banner over the red screen: the ring already shows it.
nonisolated final class AdaptationNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = AdaptationNotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.sound, .list]
    }
}

#Preview("Not started") {
    WatchPreviewHost(nightVision: true) { park, _ in DarkAdaptationView(park: park) }
}
#Preview("No place chosen") {
    WatchPreviewHost(nightVision: true) { _, _ in DarkAdaptationView(park: nil) }
}
#Preview("Before the first Start") {
    AdaptationExplainer {}.environment(\.nyx, NyxPalette(nightVision: true, highContrast: false))
}
#Preview("Info") {
    AdaptationInfo(permission: .authorized).environment(\.nyx, NyxPalette(nightVision: true, highContrast: false))
}
#Preview("Info • notifications off") {
    AdaptationInfo(permission: .denied).environment(\.nyx, NyxPalette(nightVision: true, highContrast: false))
}
#Preview("Info • notifications not asked yet") {
    AdaptationInfo(permission: .notDetermined).environment(\.nyx, NyxPalette(nightVision: true, highContrast: false))
}
#Preview("Ring • 12 min") {
    AdaptationRing(clock: AdaptationClock(start: .now.addingTimeInterval(-12*60)), now: .now)
        .environment(\.nyx, NyxPalette(nightVision: true, highContrast: false)).modifier(NightVisionFilter(enabled: true)).padding()
}
#Preview("Ring • adapted • Always-On") {
    AdaptationRing(clock: AdaptationClock(start: .now.addingTimeInterval(-40*60)), now: .now)
        .environment(\.nyx, NyxPalette(nightVision: true, highContrast: false)).modifier(NightVisionFilter(enabled: true))
        .environment(\.isLuminanceReduced, true).padding()
}
