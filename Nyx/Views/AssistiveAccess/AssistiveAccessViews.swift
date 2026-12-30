import SwiftUI
import SwiftData
import WidgetKit

/// Nyx in Assistive Access: one answer, in large type, with nothing to learn. Three choices:
/// "Tonight" (the darkest park within reach of the chosen starting point), "Saved places" and the
/// "Night vision" switch, the same one as the full app's.
/// Each park is one card: its name, the night in one phrase ("An excellent night for stars"), the Moon as it
/// will look, when true darkness begins, and a closure if the park reported one. No river,
/// calendar, journal or Ask Nyx. The same `PlanModel` and journal store as the full app; system
/// controls take Assistive Access's own large style by themselves.
struct AssistiveAccessRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.legibilityWeight) private var legibility
    @AppStorage(NightLook.nightVisionKey,store:SharedSettings.defaults) private var nightVision=false
    var body: some View {
        // High contrast throughout: amber and starlight at full strength, and the brighter red.
        let palette=NyxPalette(nightVision:nightVision,highContrast:true,boldText:legibility == .bold)
        // Each card names the night's band: it waits for the launch's cache reads as the full app's tabs do (`ScoreGate`).
        NavigationStack { AssistiveHome() }.scoreGate()
            .environment(\.nyx,palette)
            .preferredColorScheme(.dark)
            // The upkeep below carries the switch to widgets, the Control Center control, the watch and a
            // followed night's Live Activity, as in the full app (`ActiveUpkeep`).
            .background(AssistiveSavedSync(palette:palette))
            .modifier(NightVisionFilter(enabled:nightVision,red:palette.red))
            .animation(NyxMotion.spring(reduced:reduceMotion),value:nightVision)
    }
}
/// The main window's upkeep, for this scene: the full app's `RootView` does not run in Assistive
/// Access, so "Remind me" would otherwise save a park and switch reminders on without anything being
/// scheduled. The widget's snapshot, the watch and reminders follow the saved parks through the same
/// `SavedSkySync`, on the same changes as the full app (`savedUpkeep`), which keeps the last snapshot's
/// parks when the store could not open; coming forward, "tonight" through sunrise, At dusk, night vision's
/// followers and the Live Activity are the full app's too (`activeUpkeep`).
private struct AssistiveSavedSync: View {
    @Environment(\.scenePhase) private var scenePhase
    @Query private var saved: [SavedPark]
    /// Saved spots are saved places too: the model resolves their `pin:` ids from these.
    @Query private var spots: [SavedSpot]
    let palette: NyxPalette
    var body: some View {
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            .activeUpkeep(saved: saved, spots: spots, palette: palette)
            .savedUpkeep(saved: saved, spots: spots)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, DebugScenario.screen == nil { SavedSkySync.scheduleRefresh() }
            }
    }
}
/// The three choices: the guidance's limit for a home screen.
struct AssistiveHome: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @AppStorage(NightLook.nightVisionKey,store:SharedSettings.defaults) private var nightVision=false
    var body: some View {
        List {
            NavigationLink { AssistiveTonight() } label:{ Label("Tonight",systemImage:"moon.stars") }
            NavigationLink { AssistiveSaved() } label:{ Label("Saved places",systemImage:"bookmark") }
            // Night vision, shared with the full app, widgets, the Live Activity and the watch. Reads
            // the palette, so what the switch says is what the screen shows.
            Toggle(isOn:Binding(get:{ palette.nightVision },set:{ NightVisionMode.turnedByHand($0); nightVision=$0 })) { Label("Night vision",systemImage:"flashlight.on.circle") }
                // A track that stays distinct from the white thumb once the screen is red.
                .tint(palette.controlTint)
        }
        // A readable width on a wide iPad, as the full app's lists (`readableForm`); iPhone is unchanged.
        .readableForm()
        .navigationTitle("Nyx")
        .task(id: TonightReach.key(model.placesInReach().places, night: model.today)) { await Self.upkeep(model) }
    }
    /// Fresh clouds for the place Tonight names. The world catalogue and the launch's cache reads come
    /// first: until both are in, no place is named (`AssistiveTonight.best`), and their arrival need not
    /// change the task's id (a catalogue place leading a reach of a few places, abroad or with no national
    /// park in reach), so the place would otherwise never be asked about. The curated parks are asked
    /// about with the saved ones (`AssistiveSavedSync`).
    static func upkeep(_ model: PlanModel) async {
        await model.catalogReady()
        await model.cachesReady()
        guard !Task.isCancelled else { return }
        await model.prepareReach(model.placesInReach().places)
        if !Task.isCancelled, let park=AssistiveTonight.best(model) { await model.refresh([park]) }
    }
}

/// The one park for tonight, and, when the places in reach are bright or absent, the nearest dark
/// sky in one plain sentence (`DarkerSky`, the rule and words Tonight uses).
struct AssistiveTonight: View {
    @Environment(PlanModel.self) private var model
    @State private var darker:DarkerSky.Offer?
    /// The answer and the moment "tonight" is judged from: either changing hands the pick on.
    private struct Pick: Equatable { let id: String?; let night: Date }
    /// The places in reach exactly as Tonight weighs them (`PlanModel.wholeReach`): within the
    /// radius of the device under Near me, else of the starting point (the first run's choice, or the
    /// example until one is chosen), so this screen and the full app name the same place. Nil while
    /// Tonight shows its loader: the world catalogue abroad or near a border (`PlanModel.awaitingWorld`),
    /// the offline caches still being read, or abroad, tonight at hundreds of places being worked out.
    static func inReach(_ model: PlanModel) -> [Park]? { model.wholeReach }
    /// The darkest place in reach tonight.
    static func best(_ model: PlanModel) -> Park? { inReach(model).flatMap { model.ranked($0).first } }
    var body: some View {
        // `-nyx-state loading` (DEBUG captures) holds the spinner, as on Tonight.
        let inReach=DebugScenario.state=="loading" ? nil : Self.inReach(model)
        let best=inReach.flatMap { model.ranked($0).first }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if inReach == nil {
                    // Every place in reach is weighed before one is named, or "nothing is close enough" said.
                    ProgressView { Text("Finding tonight's darkest place").font(.title3).multilineTextAlignment(.center) }.controlSize(.large).frame(maxWidth: .infinity)
                } else if let park=best {
                    AssistiveParkCard(park: park, reminder: true)
                } else {
                    Text("No park or dark-sky place is close enough tonight. Ask someone to choose a starting point in Nyx.").font(.title2).fixedSize(horizontal: false, vertical: true)
                }
                if inReach != nil, let darker {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(DarkerSky.headline(darker)).font(.title2).fixedSize(horizontal: false, vertical: true)
                        Text(DarkerSky.shortCaution).font(.title3).fixedSize(horizontal: false, vertical: true)
                    }.accessibilityElement(children: .combine)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                // The card keeps a readable column on a wide iPad; the scroll view still spans the window.
                .readableColumn()
        }
        .navigationTitle("Tonight")
        .assistiveAccessNavigationIcon(systemImage: "moon.stars")
        .task(id: TonightReach.key(model.placesInReach().places, night: model.today)) { await model.prepareReach(model.placesInReach().places) }
        // The place shown is the one the widgets and Apple Watch follow, as on Tonight, whose rule this is
        // (`PlanModel.tonightPickID`): once a starting point is chosen, never while the loader shows, and
        // stamped again when the night turns over.
        .onChange(of: inReach == nil ? nil : Pick(id: model.startChosen ? best?.id : nil, night: model.today), initial: true) { _, pick in
            if let pick, DebugScenario.screen == nil { model.tonightPickID=pick.id }
        }
        .task(id: inReach.flatMap { Self.darkerKey(model, $0) }) {
            guard let from=model.reachOrigin, let reach=Self.inReach(model), Self.darkerKey(model, reach) != nil else { darker=nil; return }
            let radius=model.radiusMeters, darkest=DarkerSky.darkestInReach(reach)
            let offer=await Task.detached(priority: .utility) { DarkerSky.offer(from: from, radiusMeters: radius, darkestInReach: darkest) }.value
            if !Task.isCancelled { darker=offer }
        }
    }
    /// What the nearest dark sky depends on; nil when a place in reach is dark already. Worked out only once
    /// the places in reach are known (`inReach`), so no offer shows under the spinner.
    static func darkerKey(_ model: PlanModel, _ reach: [Park]) -> String? {
        guard let from=model.reachOrigin else { return nil }
        let darkest=DarkerSky.darkestInReach(reach)
        guard DarkerSky.needed(darkestInReach: darkest) != nil else { return nil }
        return String(format: "%.3f,%.3f,%.0f,%d", from.latitude, from.longitude, model.radiusMeters, darkest ?? 0)
    }
}

/// The same card for each saved park.
struct AssistiveSaved: View {
    @Environment(PlanModel.self) private var model
    @Query(sort: \SavedPark.savedAt) private var saved: [SavedPark]
    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                let parks=saved.compactMap { model.park($0.parkID) }
                if parks.isEmpty {
                    Text("No saved places yet. Places you save in Nyx appear here.").font(.title2).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(parks) { park in AssistiveParkCard(park: park, reminder: false) }
            }.padding(20).readableColumn()
        }
        .navigationTitle("Saved places")
        .assistiveAccessNavigationIcon(systemImage: "bookmark")
        .task { await model.refresh(saved.compactMap { model.park($0.parkID) }) }
    }
}

/// One park, one night, said simply.
struct AssistiveParkCard: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedPark]
    @AppStorage("notificationsEnabled") private var reminders=false
    @State private var explains=false
    /// A save that could not be stored: "Saved places unavailable", as everywhere else (`parkSaveAlert`).
    @State private var saveFailed=false
    let park: Park
    /// Offers "Remind me" (Tonight's park), which saves the park and turns on reminders.
    var reminder: Bool
    private var night: Night { model.night(park) }
    private var isSaved: Bool { saved.contains { $0.parkID == park.id } }
    var body: some View {
        let night=night
        VStack(alignment: .leading, spacing: 18) {
            Text(park.shortName).font(.system(.largeTitle, design: .serif).weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            // A closure is the second thing said, before the night itself, as on every other surface:
            // the warning glyph in its red, the words in starlight, named in full here (`ClosureLabel`).
            AccessLabels(lines: AccessLine.lines(park, closure: model.closure(park), danger: model.danger(park)), named: true, font: .title3.weight(.semibold))
            Text(Self.word(night)).font(.title.weight(.semibold)).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
            MoonView(geometry: AstronomyEngine().moon(for: night).geometry).frame(maxWidth: 200).frame(maxWidth: .infinity)
            Text(Self.darkLine(night)).font(.title2).fixedSize(horizontal: false, vertical: true)
            // Not offered when saved parks could not be opened: the park would not stay saved.
            if reminder && !model.journalUnavailable && NotificationScheduler.canRemind(park) {
                if !(isSaved && reminders) {
                    Button { remind() } label:{ Label("Remind me", systemImage: "bell").frame(maxWidth: .infinity, minHeight: 56) }
                        .buttonStyle(.borderedProminent).foregroundStyle(Color.black)
                        .accessibilityHint("Nyx will tell you when a night here looks very dark.")
                } else {
                    Label("Nyx will remind you about dark nights here.", systemImage: "bell.fill").font(.title3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $explains) { RemindersExplainer { granted in reminders=granted }.nyxPresentation() }
        .parkSaveAlert(isPresented: $saveFailed, journalUnavailable: model.journalUnavailable)
    }
    /// "An excellent night for stars", or "An excellent night for stars, clouds not known yet" without a
    /// cloud forecast.
    static func word(_ night: Night) -> String {
        let word=sentence(night.score.band)
        return night.score.hasForecast ? word : Phrase.clauses([word, String(localized: "clouds not known yet")])
    }
    /// The night's band in a whole phrase, one per band: "Good night" alone reads as a farewell, and
    /// so do "Gute Nacht", "Bonne nuit" and "Buenas noches".
    static func sentence(_ band: ScoreBand) -> String {
        switch band {
        case .pristine: String(localized: "A pristine night for stars")
        case .excellent: String(localized: "An excellent night for stars")
        case .good: String(localized: "A good night for stars")
        case .fair: String(localized: "A fair night for stars")
        case .poor: String(localized: "A poor night for stars")
        }
    }
    /// "Dark from 8:40 PM", or the plain words for a night without true darkness.
    static func darkLine(_ night: Night) -> String {
        guard let start=night.sky.darkStart, night.sky.darkHours>0 else { return SkyConditions.noDarknessMessage(tonight: true) }
        return String(localized: "Dark from \(night.park.time(start))")
    }
    /// Saves the park, then asks about reminders; a save that could not be stored is undone and said.
    private func remind() {
        if !isSaved {
            context.insert(SavedPark(parkID: park.id))
            do { try context.save() } catch { context.rollback(); saveFailed=true; return }
        }
        if !reminders { explains=true }
    }
}

#Preview("Assistive Access", traits: .assistiveAccess) { AssistiveAccessRoot().environment(PlanModel()).modelContainer(for: [SavedPark.self, JournalEntry.self, SavedSpot.self], inMemory: true) }
#Preview("Tonight card • closes at night") { let m=PlanModel(); if let p=m.park("pefo") { ScrollView { AssistiveParkCard(park: p, reminder: true).padding() }.environment(m).modelContainer(for: [SavedPark.self, JournalEntry.self], inMemory: true).background(Color.black) } }
#Preview("Tonight card") { let m=PlanModel(); if let p=m.home { ScrollView { AssistiveParkCard(park: p, reminder: true).padding() }.environment(m).modelContainer(for: [SavedPark.self, JournalEntry.self], inMemory: true).background(.black).preferredColorScheme(.dark) } }
