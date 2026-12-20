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
    @State private var query = ""
    @State private var showCredits = VisionDebug.isEnabled("vision-credits")
    @State private var showPrivacy = ["vision-privacy", "vision-privacy-bottom", "vision-privacy-end"].contains { VisionDebug.isEnabled($0) }
    /// True while the sky is opening or closing, so a second tap cannot start a second transition.
    @State private var skyBusy = false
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
                .searchable(text: $query, prompt: Text("Search parks"))
                .navigationTitle(Text("Nyx"))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showPrivacy = true } label: { Label("Your privacy", systemImage: "hand.raised") }
                            .help(Text("Your privacy"))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showCredits = true } label: { Label("Credits", systemImage: "info.circle") }
                            .help(Text("Credits"))
                    }
                }
        } detail: {
            NightDetail()
                .toolbar {
                    // Always in reach, wherever the detail is scrolled: into the sky and back out.
                    ToolbarItem(placement: .topBarTrailing) { skyButton }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { openWindow(id: MoonVolume.id) } label: { Label("The Moon on your table", systemImage: "moon.circle") }
                            .help(Text("The Moon on your table"))
                            .accessibilityHint(Text("Opens this night's Moon as a globe you can place in the room"))
                            .disabled(model.plan == nil)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $model.constellations) { Label("Constellations", systemImage: "point.3.connected.trianglepath.dotted") }
                            .toggleStyle(.button)
                            .help(Text("Constellations"))
                            .accessibilityHint(Text("Shows or hides the constellation figures in the sky"))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Toggle(isOn: $model.nightVision) { Label("Night vision", systemImage: model.nightVision ? "flashlight.on.circle.fill" : "flashlight.off.circle") }
                            .toggleStyle(.button)
                            .accessibilityHint(Text("Turns the window and the sky a dim red that keeps your eyes adapted to the dark"))
                    }
                }
        }
        .sheet(isPresented: $showCredits) { CreditsView().environment(\.visionPalette, palette).modifier(DebugTypeSize()) }
        .sheet(isPresented: $showPrivacy) { YourPrivacyView().environment(model).environment(\.visionPalette, palette).modifier(DebugTypeSize()) }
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
            if let handoff = ParkHandoff(userInfo: activity.userInfo) { model.open(handoff) }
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
    private var skyButton: some View {
        let open = model.immersiveOpen
        return Button { Task { await toggleSky() } } label: {
            Label(open ? "Leave the sky" : "Stand under this sky", systemImage: open ? "xmark" : "sparkles")
        }
        // Black on starlight, as the iPhone's primary buttons (amber is the score's and light's alone).
        // Night vision's grey button keeps its white label, which the red filter then tints.
        .buttonStyle(.borderedProminent).tint(model.nightVision ? .white.opacity(0.12) : NyxPalette.starlight.opacity(0.85))
        .foregroundStyle(model.nightVision ? Color.white : Color.black)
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
    /// Opens the asked-for park on tonight, and its sky when asked. The first planner window to be
    /// active takes the request, so a second window never opens the sky twice. While the sky is
    /// opening or closing it cannot open again yet, so the request is kept until that ends.
    private func answerIntent() async {
        guard scenePhase == .active, let request = model.intentRequest else { return }
        if request.sky, skyBusy { return }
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
            Button("OK", action: dismiss).keyboardShortcut(.defaultAction)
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
/// first nights are scored. A new ranking (a night stepped to, a forecast arriving) moves the rows
/// on the shared spring, and at once under Reduce Motion; a chosen park that was in view stays in
/// view, and someone reading further down is left where they are. While it is scored, the last
/// ranking stays.
struct ParkList: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The rows on screen now, by park id; read only when the order changes.
    @State private var inView: Set<String> = []
    /// True once this list has followed its first new ranking, which brings the chosen park into view.
    @State private var settled = false
    let query: String
    var body: some View {
        @Bindable var model = model
        let parks = model.listedParks.filter { $0.matches(query) }, inputs = model.inputs
        let order = model.listedParks.map(\.id)
        ScrollViewReader { proxy in
            List(selection: $model.selectedID) {
                Section {
                    ForEach(parks) { park in
                        ParkRow(park: park, night: model.listNights[park.id], closure: inputs.closure(park), notes: inputs.spoken(park, night: model.listNights[park.id])).tag(park.id)
                            .onAppear { inView.insert(park.id) }
                            .onDisappear { inView.remove(park.id) }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(nightName)
                        // What a row reading "Estimate" rests on, in the iPhone's words (`UsualCloudsNote`), only
                        // when a row shown reads it.
                        if let note = UsualCloudsNote(parks.compactMap { model.listNights[$0.id] }) {
                            Text(note.estimate).font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
                        }
                        // What no score below counts yet (smoke, closures), said once rather than in every row.
                        if let note = inputs.listNote(model.parks, nights: model.listNights) {
                            Text(note).font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
                        }
                        // Outside the US, said before anyone looks for a park near them: the iPhone and iPad
                        // app covers the world; the headset, the U.S. national parks.
                        if Self.showsScope {
                            Text("Nyx on Apple Vision Pro covers the U.S. national parks. Saved spots and places abroad stay on your iPhone and iPad.")
                                .font(.caption).foregroundStyle(palette.muted).textCase(nil).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .overlay {
                if model.parks.isEmpty { ParkDataUnavailable() }
                else if parks.isEmpty { ContentUnavailableView.search(text: query) }
            }
            // Rows travel to their new places on the shared spring; under Reduce Motion they are simply there.
            .animation(reduceMotion ? nil : NyxMotion.spring, value: order)
            // The chosen park stays in view as the rows move, scrolled no further than it takes. A
            // forecast arriving never pulls the list back from where someone has scrolled to.
            .onChange(of: order) {
                guard let selected = model.selectedID, parks.contains(where: { $0.id == selected }), !settled || inView.contains(selected) else { return }
                settled = true
                withAnimation(reduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo(selected) }
            }
        }
    }
    /// Where the device's region is not the US (as the iPhone's onboarding decides its first sentence).
    static var showsScope: Bool { VisionDebug.isEnabled("vision-abroad") || !inUS(Locale.current.region?.identifier) }
    /// The United States and its territories, as on iPhone (`HomeRegion`).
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
/// night has no full cloud forecast (the iPhone's compact words); under the name, the park's
/// closure, as in the iPhone's Parks list. VoiceOver hears the closure, or that closures or smoke
/// are not counted (`ScoreInputs.spoken`), after the score. At accessibility sizes the row stacks,
/// as the iPhone's rows do: the name takes the row's whole width (never broken mid-word beside the
/// score), the score and band under it, then the closure, rather than a word to a line beside the score.
struct ParkRow: View {
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let park: Park
    let night: Night?
    var closure: String?
    var notes: [String] = []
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
                    if let closure {
                        VisionCaution(text: Text(closure)).font(.caption)
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        if let closure {
                            VisionCaution(text: Text(closure)).font(.caption).padding(.top, 2)
                        }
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
        // carry the closure, or that closures or smoke are not counted.
        .accessibilityLabel(night.map { Text(verbatim: Sentences.join([$0.spokenRow(closure: nil, withBasis: true)]+notes)) } ?? Text(park.name))
        .accessibilityValue(night == nil ? Text("Computing") : Text(verbatim: ""))
    }
    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(park.shortName).font(.system(.body, design: .serif))
            Text(park.statesLine).font(.caption).foregroundStyle(palette.muted)
        }
    }
    private func numeral(_ night: Night) -> some View {
        Text(night.score.value, format: .number).scoreNumeral(.title2, accent: palette.accent)
    }
    private func band(_ night: Night) -> some View {
        Text(night.compactBandLabel).font(.caption2).foregroundStyle(palette.muted)
    }
}

#if DEBUG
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

#Preview("Park list, largest accessibility size") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 30, issued: .now)
    model.nightOffset = 20
    return NavigationStack { ParkList(query: "") }.environment(model).frame(width: 420).dynamicTypeSize(.accessibility5)
}

#Preview("Park list, night vision") {
    let model = VisionModel(now: .now)
    model.nightVision = true
    return NavigationStack { ParkList(query: "") }.environment(model)
        .environment(\.visionPalette, VisionPalette(nightVision: true))
        .modifier(NightVisionFilter(enabled: true, red: VisionPalette(nightVision: true).base.red))
}
#endif
