import SwiftUI

/// The planner: every park with its score for the chosen night, and one park's
/// night in full. The ornament below steps nights and scrubs the night's clock, for the window and
/// for the immersive sky alike.
struct PlannerWindow: View {
    static let id = "planner"
    @Environment(VisionModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var showCredits = VisionDebug.isEnabled("vision-credits")
    @State private var showPrivacy = ["vision-privacy", "vision-privacy-bottom", "vision-privacy-end"].contains { VisionDebug.isEnabled($0) }
    /// True while the sky is opening or closing, so a second tap cannot start a second transition.
    @State private var skyBusy = false
    /// What Handoff, Siri or Shortcuts asked for while Credits or Your privacy stood over the window:
    /// done once that sheet has gone, so the park asked for is seen (`uncovered`).
    @State private var afterSheet: (() -> Void)?
    /// Whether this window is counted in `model.plannerWindows`.
    @State private var counted = false
    /// The handoff-elsewhere message, shown by the alert or by the red sheet as night vision is off or on.
    private func handoffElsewhere(nightVision: Bool) -> Binding<Bool> {
        Binding(get: { model.handoffElsewhere && model.nightVision == nightVision }, set: { if !$0 { model.handoffElsewhere=false } })
    }
    var body: some View {
        @Bindable var model = model
        let palette = VisionPalette(nightVision: model.nightVision, highContrast: contrast == .increased, solid: reduceTransparency || contrast == .increased, boldText: legibilityWeight == .bold)
        NavigationSplitView {
            ParkList(query: query)
                .modifier(ParkSearch(text: $query, palette: palette))
                .modifier(SteadyBar(palette: palette))
                .navigationTitle(Text("Nyx"))
                .toolbar {
                    // `help` is VoiceOver's hint too: the empty hint keeps it from saying the button's name twice.
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showPrivacy = true } label: { Label("Your privacy", systemImage: "hand.raised") }
                            .quietAtNight(palette, mark: true)
                            .help(Text("Your privacy")).accessibilityHint(Text(verbatim: ""))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showCredits = true } label: { Label("Credits", systemImage: "info.circle") }
                            .quietAtNight(palette, mark: true)
                            .help(Text("Credits")).accessibilityHint(Text(verbatim: ""))
                    }
                }
        } detail: {
            NightDetail()
                .modifier(SteadyBar(palette: palette))
                .toolbar {
                    // Always in reach, wherever the detail is scrolled: into the sky and back out.
                    ToolbarItem(placement: .topBarTrailing) { skyButton(palette) }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { model.moonAsked += 1; openWindow(id: MoonVolume.id) } label: { Label("The Moon on your table", systemImage: "moon.circle") }
                            .quietAtNight(palette, mark: true)
                            .help(Text("The Moon on your table"))
                            .accessibilityHint(Text("Opens this night's Moon as a globe you can place in the room"))
                            .disabled(model.plan == nil)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $model.constellations) { Label("Constellations", systemImage: model.constellations ? "point.3.filled.connected.trianglepath.dotted" : "point.3.connected.trianglepath.dotted") }
                            .toggleStyle(QuietToggle(palette: palette))
                            .help(Text("Constellations"))
                            .accessibilityHint(Text("Shows or hides the constellation figures in the sky"))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $model.nightVision) { Label("Night vision", systemImage: model.nightVision ? "flashlight.on.circle.fill" : "flashlight.off.circle") }
                            .toggleStyle(QuietToggle(palette: palette))
                            // The iPhone's names for Voice Control; "Flashlight" too, as it is the glyph on screen.
                            .accessibilityInputLabels([Text("Night vision"), Text("Red light"), Text("Red screen"), Text("Flashlight")])
                            .help(Text("Night vision"))
                            .accessibilityHint(Text("Turns the window and the sky a dim red that keeps your eyes adapted to the dark"))
                    }
                }
        }
        .sheet(isPresented: $showCredits, onDismiss: sheetClosed) { CreditsView().environment(\.visionPalette, palette).modifier(DebugTypeSize()) }
        .sheet(isPresented: $showPrivacy, onDismiss: sheetClosed) { YourPrivacyView().environment(model).environment(\.visionPalette, palette).modifier(DebugTypeSize()) }
        .ornament(visibility: model.parks.isEmpty ? .hidden : .visible, attachmentAnchor: .scene(.bottom), contentAlignment: .top) {
            // An ornament takes nothing from the window's environment: the debug type size too.
            NightControls().environment(\.visionPalette, palette).modifier(DebugTypeSize())
        }
        .environment(\.visionPalette, palette)
        .modifier(NightVisionWindow(enabled: model.nightVision, palette: palette))
        .modifier(DebugTypeSize())
        .task {
            if let body = VisionDebug.body { model.selectedBody = body }
            if VisionDebug.isEnabled("vision-no-lines") { model.constellations = false }
            if VisionDebug.isEnabled("vision-moon") {
                openWindow(id: MoonVolume.id)
                // DEBUG: `-nyx-vision-moon-only` closes the planner once the Moon is out, so the Moon stands alone in the room.
                if VisionDebug.isEnabled("vision-moon-only") { try? await Task.sleep(for: .seconds(2)); dismissWindow(id: Self.id) }
            }
            if VisionDebug.isEnabled("vision-widget-shots") { VisionWidgetShots.render() }
            if VisionDebug.isEnabled("vision-shower") {
                // DEBUG: `-nyx-vision-shower` chooses the next meteor shower's row once it is worked out.
                while model.shower == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
                if let row = model.shower?.rows.first { model.openShower(row, reduceMotion: true); try? await Task.sleep(for: .seconds(1)) }
            }
            if VisionDebug.isEnabled("vision-immersive") { await toggleSky() }
            // DEBUG: `-nyx-vision-skyonly` closes the window once the sky is open, for screenshots of the sky alone.
            if VisionDebug.isEnabled("vision-skyonly"), model.immersiveOpen { dismissWindow(id: Self.id) }
        }
        // Tonight moves on at the park's sunrise, however long the headset kept Nyx suspended.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await model.keepClock()
        }
        // The Moon volume offers a way back here only while every planner window is closed. A window
        // counts while it is on screen: closed, its scene goes to the background before it disappears.
        .onAppear { count(true) }
        .onDisappear { count(false) }
        // While the window is in use: the parks' cloud forecast, asked for again only when six hours old.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await model.keepForecastsFresh()
        }
        // A park and night handed off from Nyx on iPhone or iPad: that park, that night, in this window.
        .onContinueUserActivity(ParkHandoff.type) { activity in
            if let handoff = ParkHandoff(userInfo: activity.userInfo) { uncovered { model.open(handoff) } }
        }
        // The system's alert, except in night vision, where it would be the one white panel: the same
        // words in a small sheet the red filter reaches, as Credits and Your privacy are.
        .alert(Text(HandoffElsewhere.title), isPresented: handoffElsewhere(nightVision: false)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(HandoffElsewhere.message)
        }
        .sheet(isPresented: handoffElsewhere(nightVision: true)) {
            HandoffElsewhere { model.handoffElsewhere=false }.environment(\.visionPalette, palette).modifier(DebugTypeSize())
        }
        // And back: the park and night in this window, for Nyx on iPhone or iPad to continue.
        .modifier(VisionHandoff(park: model.park, night: model.park.map { model.night(for: $0) }))
        // Siri or Shortcuts asked for a park, or to stand under its sky: answered once this window is active.
        .task(id: Asked(request: model.intentRequest?.id, active: scenePhase == .active)) { await answerIntent() }
        // A request to stand under the sky that came mid-transition waits for it to end.
        .onChange(of: skyBusy) { _, busy in
            if !busy, model.intentRequest != nil { Task { await answerIntent() } }
        }
        .onChange(of: scenePhase) { _, phase in
            count(phase != .background)
            // The window holds every control for the sky. With the last one closed, it would leave
            // someone standing in a sky they cannot change or leave except by the Digital Crown, so
            // the sky closes with it; another planner window still open keeps it. Opening Nyx again
            // brings the window back.
            guard phase == .background, model.plannerWindows == 0, model.immersiveOpen, !VisionDebug.isEnabled("vision-skyonly") else { return }
            Task { await dismissImmersiveSpace(); model.immersiveOpen = false }
        }
    }
    /// Whether the sky button can say its words beside the park's name. The system cuts a title that meets the
    /// buttons, and the name comes first: "Black Canyon of the Gunnison" needs the room in every language, "Great
    /// Smoky Mountains" in German, and at accessibility sizes the words grow into shorter names too.
    private var skyInWords: Bool { !typeSize.isAccessibilitySize && (model.plan?.park.shortName.count ?? 0) <= 20 }
    private func skyButton(_ palette: VisionPalette) -> some View {
        let open = model.immersiveOpen
        return Button { Task { await toggleSky() } } label: {
            let label = Label(open ? "Leave the sky" : "Stand under this sky", systemImage: open ? "xmark" : "sparkles")
            if skyInWords { label.labelStyle(.titleAndIcon) } else { label.labelStyle(.iconOnly) }
        }
        .help(open ? Text("Leave the sky") : Text("Stand under this sky"))
        // Black on starlight, as the iPhone's primary buttons (amber is the score's and light's alone).
        // The fill stops short of the score's own brightness, so the score stays the brightest thing in the window.
        // In night vision, the quiet fill of every other button. In words, not a mark
        // alone, where the park's name leaves room (`skyInWords`): it is what the window is for, and no switch
        // beside it can be taken for it.
        .fontWeight(.semibold)
        .quietAtNight(palette)
        .buttonStyle(.borderedProminent).tint(NyxPalette.starlight.opacity(0.75))
        .foregroundStyle(Color.black)
        .disabled(skyBusy || model.plan == nil)
        .accessibilityHint(open ? Text("Returns to the room. The window stays where it is.")
                                : Text("Surrounds you with this park's computed sky at the time on the clock below the window"))
    }
    /// Counts this window among the open planner windows, or no longer, once each way.
    private func count(_ open: Bool) {
        guard open != counted else { return }
        counted = open
        model.plannerWindows = max(0, model.plannerWindows+(open ? 1 : -1))
    }
    private struct Asked: Hashable { let request: UUID?; let active: Bool }
    /// Runs `act` with neither Credits nor Your privacy over the window: at once when none is open,
    /// else after the open one has closed (an alert or the sky asked for while a sheet is on its way
    /// out can be lost). Asked again before then, only the newest is done.
    private func uncovered(_ act: @escaping () -> Void) {
        guard showCredits || showPrivacy || afterSheet != nil else { act(); return }
        afterSheet = act
        showCredits = false
        showPrivacy = false
    }
    private func sheetClosed() {
        let act = afterSheet
        afterSheet = nil
        act?()
    }
    /// Opens the asked-for park on tonight, and its sky when asked. The first planner window to be
    /// active takes the request, so a second window never opens the sky twice. While the sky is
    /// opening or closing it cannot open again yet, so the request is kept until that ends; and
    /// while Credits or Your privacy is open, until it has closed.
    private func answerIntent() async {
        guard scenePhase == .active, let request = model.intentRequest else { return }
        if request.sky, skyBusy { return }
        guard !showCredits, !showPrivacy, afterSheet == nil else { uncovered { Task { await answerIntent() } }; return }
        model.intentRequest = nil
        model.openTonight(request.parkID)
        if request.sky, !model.immersiveOpen { await toggleSky() }
    }
    private func toggleSky() async {
        guard !skyBusy else { return }
        skyBusy = true
        defer { skyBusy = false }
        if model.immersiveOpen { await dismissImmersiveSpace(); model.immersiveOpen = false; return }
        if case .opened = await openImmersiveSpace(id: SkySpace.id) { model.immersiveOpen = true }
    }
}

/// A toolbar switch kept under the score's brightness. The system's own, when on, is a full white disc, the
/// brightest thing in the window and most of all in night vision. On: the symbol's filled form in a ring, as
/// the chosen park and night are ringed. Off: the symbol on the plain disc of the buttons beside it.
/// VoiceOver and Voice Control have the system's switch.
struct QuietToggle: ToggleStyle {
    let palette: VisionPalette
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label.labelStyle(.iconOnly).foregroundStyle(palette.ink).frame(width: 44, height: 44)
                .background { Circle().fill(palette.quietFill) }
                .overlay {
                    if configuration.isOn { Circle().strokeBorder(palette.quietRing, lineWidth: 2) }
                    else if let outline = palette.quietOutline { Circle().strokeBorder(outline, lineWidth: 1) }
                }
                .contentShape(.hoverEffect, .circle).hoverEffect()
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}
/// The bar behind a column's title and buttons. Under Reduce Transparency the system draws it a solid grey,
/// which night vision's red made the brightest area in the window, and visionOS ignores a colour set for it
/// (tried on visionOS 26). So it is hidden there and in night vision, and the window's own panel stands behind the
/// title: the night fades out below it, and the list ends at its search field. Otherwise the glass, asked for by
/// name: `.automatic` after `.hidden` leaves the bar out, and the rows run through the title.
private struct SteadyBar: ViewModifier {
    let palette: VisionPalette
    func body(content: Content) -> some View {
        content.toolbarBackgroundVisibility(palette.nightVision || palette.solid ? .hidden : .visible, for: .navigationBar)
    }
}

/// Night vision on the window: every colour to a dim red over a near-black panel instead of grey glass.
/// "Only national parks here" in night vision: a handed-off spot or place abroad, said in red.
struct HandoffElsewhere: View {
    static let title: LocalizedStringResource = "Only national parks here"
    static let message: LocalizedStringResource = "Nyx on Apple Vision Pro covers the U.S. national parks. Saved spots and places abroad stay on your iPhone and iPad."
    @Environment(\.visionPalette) private var palette
    let dismiss: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Text(Self.title).font(.system(.title2, design: .serif)).foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader)
            Text(Self.message).font(.body).foregroundStyle(palette.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("OK", action: dismiss).quietAtNight(palette).keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(maxWidth: 440)
        .modifier(NightVisionFilter(enabled: palette.nightVision, red: palette.base.red))
        .background { if palette.nightVision { palette.nightPanel } }
    }
}
private struct NightVisionWindow: ViewModifier {
    let enabled: Bool
    let palette: VisionPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .modifier(NightVisionFilter(enabled: enabled, red: palette.base.red))
            .background { if enabled { palette.nightPanel } }
            .animation(NyxMotion.spring(reduced: reduceMotion), value: enabled)
    }
}
struct DebugTypeSize: ViewModifier {
    func body(content: Content) -> some View {
        if let size = VisionDebug.typeSize { content.dynamicTypeSize(size) } else { content }
    }
}

/// Every park, darkest first for the chosen night (`VisionModel.listedParks`, the iPhone's ranking
/// as Tonight lists it), each with its score and any closure beside it; alphabetical until the
/// first nights are scored. The first ranking leaves the list at its top, the darkest park in
/// view, under the next meteor shower where one is close (`ShowerSection`). A later one (a night stepped to, a forecast arriving) moves the rows
/// on the shared spring, and at once under Reduce Motion; a chosen park that was in view stays in
/// view, and someone reading further down is left where they are. While it is scored, the last
/// ranking stays.
struct ParkList: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The rows on screen now, by park id; read only when the order changes.
    @State private var inView: Set<String> = []
    /// True once the parks have been ranked: the first ranking, which replaces the alphabetical
    /// list at launch, never scrolls.
    @State private var ranked = false
    /// The chosen row and the ring behind it, lit together under the eyes.
    @Namespace private var chosenRow
    let query: String
    var body: some View {
        @Bindable var model = model
        let parks = model.listedParks.filter { $0.matches(query) }, inputs = model.inputs
        let order = model.listedParks.map(\.id), nights = parks.compactMap { model.listNights[$0.id] }
        // What no score in the list counts yet, drawn once in the list's notes, so the rows need not say it.
        let uncounted = inputs.listNote(model.parks, nights: model.listNights), smokeDrawn = ScoreInputs.saysSmoke(uncounted)
        // Ranked, the parks that close every night stand last, under their own small heading; the ranked list is
        // only parted there, never sorted again. Alphabetical until the first nights are scored, with no heading.
        let parted = model.listNights.isEmpty ? (open: parks, last: []) : NightPlanner.partedAtNight(parks) { $0 }
        ScrollViewReader { proxy in
            List(selection: $model.selectedID) {
                // First, and only in the whole list: a search is for a park.
                if query.isEmpty { ShowerSection() }
                Section {
                    ForEach(parted.open) { park in
                        row(park, inputs: inputs, smokeDrawn: smokeDrawn)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 4) {
                        // Nyx's own section heading, in ink: left to itself the system draws headings and names in
                        // a dimmer colour of its own, 4.16:1 for protan eyes through night vision's red.
                        VisionEyebrow(verbatim: nightName)
                        if !typeSize.isAccessibilitySize { notes(nights, uncounted: uncounted) }
                    }
                    .padding(.leading, Self.inset)
                    .animation(nil, value: nightName)
                } footer: {
                    // At accessibility sizes the notes would fill the first screen, with no park in it: they follow the
                    // open parks instead. The rows say "Early look" and "Estimate" themselves.
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) { notes(nights, uncounted: uncounted) }.padding(.leading, Self.inset)
                    }
                }
                if !parted.last.isEmpty {
                    Section {
                        ForEach(parted.last) { park in row(park, inputs: inputs, smokeDrawn: smokeDrawn) }
                    } header: {
                        VisionEyebrow(text: "Listed last").padding(.leading, Self.inset)
                    }
                }
            }
            .overlay {
                if model.parks.isEmpty { ParkDataUnavailable() }
                else if parks.isEmpty {
                    // The system's words, in its own translations; its grey is too dim through night vision's red.
                    ContentUnavailableView.search(text: query).foregroundStyle(palette.ink, palette.muted, palette.muted)
                }
            }
            // Rows travel to their new places on the shared spring; under Reduce Motion they are simply there.
            .animation(reduceMotion ? nil : NyxMotion.spring, value: order)
            // A list opened after the launch ranking (a second window) is already on it.
            .onAppear { ranked = !model.listNights.isEmpty }
            // The chosen park stays in view as the rows move, scrolled no further than it takes. The
            // launch ranking leaves the list at its top, on the darkest park.
            // A forecast arriving never pulls the list back from where someone has scrolled to.
            .onChange(of: order) {
                guard ranked else { ranked = true; return }
                guard let selected = model.selectedID, parks.contains(where: { $0.id == selected }), inView.contains(selected) else { return }
                // One of the first rows goes toward the foot, which the list's own top stops: scrolled no further
                // than it takes, the first row came to rest under the search field, with the night's name above it.
                withAnimation(reduceMotion ? nil : NyxMotion.spring) {
                    if order.prefix(4).contains(selected) { proxy.scrollTo(selected, anchor: .bottom) } else { proxy.scrollTo(selected) }
                }
            }
        }
    }
    /// What the list's scores rest on, each said once for every row.
    @ViewBuilder private func notes(_ nights: [Night], uncounted: String?) -> some View {
        // What a row reading "Early look" does with its forecast, then what one reading "Estimate"
        // rests on, in the iPhone's words (`UsualCloudsNote`): each only when a row listed reads it, on
        // its own line, so neither's words are taken for the other's.
        if let early = UsualCloudsNote.plain(nights.filter { $0.basis.isEarlyLook }) {
            Text(early).font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
        }
        if let note = UsualCloudsNote(nights) {
            Text(note.estimate).font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
        }
        // What no score in the list counts yet (smoke, closures), said once rather than in every row.
        if let uncounted {
            Text(uncounted).font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
        }
        // Outside the US, said before anyone looks for a park near them: the iPhone and iPad
        // app covers the world; the headset, the U.S. national parks.
        if Self.showsScope {
            Text("Nyx on Apple Vision Pro covers the U.S. national parks. Saved spots and places abroad stay on your iPhone and iPad.")
                .font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
        }
    }
    /// Room between the words and the chosen row's ring, the same on every row and heading, so nothing shifts.
    static let inset: CGFloat = 8
    private func row(_ park: Park, inputs: ScoreInputs, smokeDrawn: Bool) -> some View {
        let chosen = park.id == model.selectedID, gaze = HoverEffectGroup(chosenRow), night = model.listNights[park.id]
        return ParkRow(park: park, night: night, closure: inputs.closure(park), notes: inputs.spokenAccess(park, night: night, smokeDrawn: smokeDrawn))
            // The rows travel to their places, but another night's words and score are there at once.
            .animation(nil, value: night?.id)
            .padding(.leading, Self.inset)
            .tag(park.id)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .hoverEffect(in: gaze, isEnabled: chosen) { effect, _, _ in effect }
            .listRowBackground(chosen ? SelectedRow(gaze: gaze) : nil)
            // The system's highlight lightens a row, and the chosen one would lose contrast: its ring answers instead.
            .listRowHoverEffectDisabled(chosen)
            .onAppear { inView.insert(park.id) }
            .onDisappear { inView.remove(park.id) }
    }
    /// Where the device's region is not the US or one of its territories: there the list says it holds US parks alone.
    static var showsScope: Bool { VisionDebug.isEnabled("vision-abroad") || !inUS(Locale.current.region?.identifier) }
    /// The one rule for what counts as the US (`HomeRegion`), which the iPhone's Parks list and maps read too.
    nonisolated static func inUS(_ region: String?) -> Bool { HomeRegion.isUS(region) }
    /// The night the rows' scores are for, by name: the scored night itself, so the header never
    /// stands over another night's scores while a stepped-to night is being scored.
    private var nightName: String {
        guard let park = model.park else { return model.nightOffset == 0 ? String(localized: "Tonight") : "" }
        let night = model.listNights[park.id]?.id ?? model.night(for: park)
        return park.calendar.isDate(night, inSameDayAs: park.currentNight(at: model.now)) ? String(localized: "Tonight") : park.dayLabel(night)
    }
}
/// A park and its night: the score, and under it the band, or "Early look" / "Estimate" when the
/// night has no full cloud forecast (the iPhone's compact words); under the name, that its night sky
/// takes a boat or a plane, where it does, that the park closes every night, and its closure, as in the
/// iPhone's Parks list. VoiceOver hears the lines drawn about getting in, and that smoke is not counted
/// where the list's notes do not say so (`ScoreInputs.spokenAccess`), after the score. At accessibility sizes the row stacks,
/// as the iPhone's rows do: the name takes the row's whole width (never broken mid-word beside the
/// score), the score and band under it, then the closure, rather than a word to a line beside the score.
struct ParkRow: View {
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let park: Park
    let night: Night?
    var closure: String?
    var notes: [String] = []
    /// What is drawn about getting in, in the one order every device has. A row wraps, so both lines fit.
    private var lines: [AccessLine] { AccessLine.lines(park, closure: closure) }
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    name
                    if let night {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            numeral(night)
                            band(night)
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    ForEach(lines, id: \.self) { VisionCaution(line: $0).font(.caption) }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        ForEach(lines, id: \.self) { VisionCaution(line: $0).font(.caption).padding(.top, 2) }
                    }
                    Spacer(minLength: 8)
                    if let night {
                        VStack(alignment: .trailing, spacing: 0) {
                            numeral(night)
                            band(night)
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        // The row's words on every device (`Night.spokenRow`), with what the clouds rest on; the notes
        // carry the closure, or that smoke is not counted. The nightly closing
        // is in the row's words already, so it is said once. Before the score, the name and what is drawn.
        .accessibilityLabel(Text(verbatim: night.map { Sentences.join([$0.spokenRow(closure: nil, withBasis: true)]+notes.filter { $0 != AccessLine.closesAtNight.spoken }) }
            ?? (lines.isEmpty ? park.name : Sentences.join([Sentences.end(park.name)]+lines.map(\.spoken)))))
        .accessibilityValue(night == nil ? Text("Computing") : Text(verbatim: ""))
        // As the iPhone's row says it: a "More content" swipe away, so the list stays quick to hear.
        .accessibilityCustomContent(Self.gettingThere, park.drivable ? nil : Text("Night sky by boat or plane"))
    }
    private static let gettingThere = AccessibilityCustomContentKey(Text("Getting there"), id: "parkRow.gettingThere")
    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(park.shortName).font(.system(.body, design: .serif)).foregroundStyle(palette.ink)
            Text(park.statesLine).font(.caption).foregroundStyle(palette.muted)
            // The iPhone's mark (`ParkRow`); the park's own night says how it is reached.
            if !park.drivable {
                Label("Night sky by boat or plane", systemImage: "ferry").labelStyle(RowLabelStyle()).font(.caption).foregroundStyle(palette.muted)
            }
        }
    }
    private func numeral(_ night: Night) -> some View {
        Text(night.score.value, format: .number).scoreNumeral(.title2, accent: palette.accent)
    }
    private func band(_ night: Night) -> some View {
        Text(night.compactBandLabel).font(.caption2).foregroundStyle(palette.muted)
    }
}

/// Behind the chosen park's row: a shade darker than the list, ringed in ink, as the chosen night is in
/// "Darkest of the next 30 nights". The system's own selection lightens the glass, which left the
/// state, the band and the score too faint to read (muted words about 3.1:1, the score 2.8:1). Under the
/// eyes the ring thickens and the fill stays as it is, so the row still answers a look.
private struct SelectedRow: View {
    @Environment(\.visionPalette) private var palette
    let gaze: HoverEffectGroup
    var body: some View {
        // At the row's full size: the system at times outlines this row in a faint square (seen in the
        // simulator; its cause is not confirmed), which the ring then covers but for its corners.
        let shape = RoundedRectangle(cornerRadius: 18)
        shape.fill(palette.cardFill).strokeBorder(palette.ink, lineWidth: 2)
            .overlay {
                shape.strokeBorder(palette.ink, lineWidth: 5)
                    .hoverEffect(in: gaze) { effect, isActive, _ in effect.opacity(isActive ? 1 : 0) }
            }
    }
}

/// A small glyph and its words, close together: a plain `Label` in a list row gets a wide centred icon column.
private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
            configuration.title.fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview("Park list: Listed last, over the parks that close at night") {
    ParkList(query: "s").environment(VisionModel(now: .now)).frame(width: 360, height: 900)
}

#Preview("Quiet switches, on and off, and in night vision") {
    VStack(spacing: 24) {
        ForEach([false, true], id: \.self) { red in
            let palette = VisionPalette(nightVision: red)
            HStack(spacing: 16) {
                ForEach([true, false], id: \.self) { on in
                    Toggle(isOn: .constant(on)) { Label("Constellations", systemImage: on ? "point.3.filled.connected.trianglepath.dotted" : "point.3.connected.trianglepath.dotted") }
                        .toggleStyle(QuietToggle(palette: palette))
                }
            }
            .padding(24).background(red ? palette.nightPanel : .clear).modifier(NightVisionFilter(enabled: red, red: palette.base.red))
        }
    }
    .padding(30).glassBackgroundEffect()
}

#if DEBUG
#Preview("Park rows: by boat or plane, with and without a closure") {
    let parks = VisionModel(now: .now).parks.filter { !$0.drivable }.prefix(2)
    let now = Date.now
    return List {
        ForEach(Array(parks)) { park in
            let night = NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.currentNight(at: now)), forecast: nil, detail: nil, now: now)
            ParkRow(park: park, night: night)
            ParkRow(park: park, night: night, closure: "Ferry service suspended")
        }
    }
    .frame(width: 320)
}

#Preview("Park rows: closes at night, with and without a closure, computing") {
    let now = Date.now
    return List {
        ForEach(VisionModel(now: now).parks.filter(\.closesAtNight)) { park in
            let night = NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.currentNight(at: now)), forecast: nil, detail: nil, now: now)
            ParkRow(park: park, night: night)
            ParkRow(park: park, night: night, closure: "Dunes Drive closed for missile testing")
            ParkRow(park: park, night: nil)
        }
    }
    .frame(width: 320)
}

#Preview("Park rows: closes at night, largest accessibility size") {
    let now = Date.now
    return List {
        ForEach(VisionModel(now: now).parks.filter(\.closesAtNight)) { park in
            let night = NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.currentNight(at: now)), forecast: nil, detail: nil, now: now)
            ParkRow(park: park, night: night, closure: "Dunes Drive closed for missile testing")
        }
    }
    .frame(width: 320)
    .dynamicTypeSize(.accessibility5)
}

#Preview("Park rows: forecast and a closure, early look, usual clouds, computing") {
    let parks = Array(VisionModel(now: .now).parks.prefix(2))
    let now = Date.now
    func night(_ park: Park, days: Int, forecast: Bool) -> Night {
        let evening = park.date(park.currentNight(at: now), addingDays: days)
        return NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: evening),
                                  forecast: forecast ? VisionModel.fixture(parks: [park], cover: 20, issued: now)[park.id] : nil, detail: nil, now: now)
    }
    return List {
        ForEach(parks) { park in
            ParkRow(park: park, night: night(park, days: 0, forecast: true), closure: "Scenic drive closed for repairs", notes: [ClosureLine.spoken("Scenic drive closed for repairs")])
            ParkRow(park: park, night: night(park, days: 6, forecast: true))
            ParkRow(park: park, night: night(park, days: 20, forecast: false))
            ParkRow(park: park, night: nil)
        }
    }
}

#Preview("Park rows, largest accessibility size") {
    let parks = Array(VisionModel(now: .now).parks.prefix(3))
    let now = Date.now
    return List {
        ForEach(parks) { park in
            let evening = park.currentNight(at: now)
            let night = NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: evening), forecast: nil, detail: nil, now: now)
            ParkRow(park: park, night: night, closure: park == parks.first ? "Scenic drive closed for repairs" : nil)
        }
        ParkRow(park: parks[0], night: nil)
    }
    .frame(width: 320)
    .dynamicTypeSize(.accessibility5)
}

#Preview("Planner") {
    PlannerWindow().environment(VisionModel(now: .now))
}

#Preview("Planner, park data unavailable") {
    PlannerWindow().environment(VisionModel(now: .now, parks: []))
}

#Preview("Park list, no forecast on this headset: Estimate rows explained") {
    NavigationStack { ParkList(query: "") }.environment(VisionModel(now: .now))
}

#Preview("Park list, past the forecast") {
    // Twenty nights ahead: every row reads "Estimate", and the header says why, once.
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 30, issued: .now)
    model.nightOffset = 20
    return NavigationStack { ParkList(query: "") }.environment(model)
}

#Preview("Park list, forecast tonight, darkest first") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 10, issued: .now)
    return NavigationStack { ParkList(query: "") }.environment(model)
}

#Preview("Park list, no match") {
    NavigationStack { ParkList(query: "Atlantis") }.environment(VisionModel(now: .now))
}

#Preview("Park list, no match, night vision") {
    let palette = VisionPalette(nightVision: true)
    return NavigationStack { ParkList(query: "Atlantis") }.environment(VisionModel(now: .now)).environment(\.visionPalette, palette)
        .modifier(NightVisionFilter(enabled: true, red: palette.base.red)).background(palette.nightPanel)
}

#Preview("Park list, largest accessibility size") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 30, issued: .now)
    model.nightOffset = 20
    return NavigationStack { ParkList(query: "") }.environment(model).frame(width: 420).dynamicTypeSize(.accessibility5)
}

#Preview("Park list, largest accessibility size: its notes after the open parks") {
    // "Sand" finds parks on both sides: the notes stand between them, above "Listed last".
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 30, issued: .now)
    model.nightOffset = 20
    return NavigationStack { ParkList(query: "Sand") }.environment(model).frame(width: 420, height: 1400).dynamicTypeSize(.accessibility5)
}

#Preview("Park list, night vision") {
    let model = VisionModel(now: .now)
    model.nightVision = true
    return NavigationStack { ParkList(query: "") }.environment(model)
        .environment(\.visionPalette, VisionPalette(nightVision: true))
        .modifier(NightVisionFilter(enabled: true, red: VisionPalette(nightVision: true).base.red))
}
#endif
