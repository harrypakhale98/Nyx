import SwiftUI
import SwiftData

/// DEBUG direct-screen routes and capture fixtures, out of the app shell. `RootView` shows
/// `DebugScreen` for a route that is not a tab, runs `DebugScreens.launch` in its first task and
/// wraps its root in `debugWindows()`. In Release `DebugScenario.screen` is always nil, the launch
/// hook does nothing and the modifier hands the root back unchanged.
struct DebugScreen: View {
    let screen: String
    /// The root's palette: the Assistive Access routes take its night vision.
    let palette: NyxPalette
    @Environment(PlanModel.self) private var model
    var body: some View {
        #if DEBUG

        switch screen {
        // Keyed by the place: a catalogue place named by `-nyx-park` arrives once the catalogue is read
        // (the first park stands in until then), and its page must be its own, asking for its own tile.
        // `-nyx-night 2026-11-02`: the page opens on that night, with the real clock and forecast.
        case "detail": if let park=model.home { ParkDetailView(park:park,initialDate:DebugScenario.text("-nyx-night").flatMap(TripDay.init(iso:)).map { $0.evening(in:park) }).id(park.id) }
        // Saved spot captures: the save sheet (`-nyx-state coordinates` for typed coordinates) and a saved spot's page.
        case "save-spot": NavigationStack { SaveSpotView(source: DebugScenario.state == "coordinates" ? .coordinates : .here) }
        case "spot":
            let spot=Place(spotID:"pin:00000000-0000-4000-8000-0000000000aa",name:"Pullout off Pinto Basin Road",latitude:33.92,longitude:-115.93,
                           timeZoneID:"America/Los_Angeles",countryCode:"US",region:"California")
            ParkDetailView(park:spot).onAppear { model.setSpots(places:[spot]) }
        // `-nyx-night 2027-06-19`: that night's breakdown instead of tonight's.
        case "breakdown": if let park=model.home { ScoreBreakdownView(night:model.night(park,on:DebugScenario.text("-nyx-night").flatMap(TripDay.init(iso:)).map { $0.evening(in:park) })).task { await model.refreshForecasts(watching:[park]) } }
        case "editor": JournalEditorView()
        case "entry": JournalDetailView(entry:JournalEntry(date:.now,parkID:model.homeID,notes:"The Milky Way stretched above the ridge. A quiet hour under the stars."))
        case "onboarding": OnboardingView {}
        case "settings": SettingsView()
        case "credits": CreditsView()
        // Learn is no longer a tab: its index as Settings › About the sky pushes it.
        case "learn": LearnView()
        case "places": StartingPointPicker(nearMe:nil) { _ in }
        case "privacy": PrivacyView()
        // Your privacy → Advanced on its own, both rows opened (`-nyx-nps-key-refused` for a refused key of one's own).
        case "nps-key": Form { Section { NPSKeyField(); ForecastRequestsToday() } header:{ Eyebrow(text:"Advanced") }.openRows(palette) }
            .readableForm().nightForm().navigationTitle("Your privacy").navigationBarTitleDisplayMode(.inline)
        case "data": AboutDataView()
        // "The next six months" for the starting park (`-nyx-park` for another), for audits and captures.
        case "long-view": if let park=model.home { NavigationStack { LongViewPage(park:park) } }
        // "With the lights out" alone, as Tonight shows it from Las Vegas (to Death Valley), for audits and captures.
        case "lights-out": if let dark=model.park("deva") {
            NavigationStack { ScrollView { Panel { LightsOutFigure(target:LightsOut.Target(place:dark,meters:dark.distanceMeters(latitude:36.17,longitude:-115.14),homeClass:8,homeKnown:true,
                                                                                          best:NightPlanner.best(model.nights(dark,from:model.tonight(dark),count:NightPlanner.horizon))),origin:"Las Vegas") }.padding(24) }
                .background(NightBackground(park:dark,night:model.tonight(dark))).navigationTitle(dark.shortName).navigationBarTitleDisplayMode(.inline) }
        }
        // The Sky glow panel (what city light takes, light pollution, Protect this sky) and viewing spots for one park:
        // `-nyx-park deva | grca | sequ`; `-nyx-glow-compare city` opens the illustration on the city's sky (here and on the park page).
        case "light": if let park=model.home { NavigationStack { ScrollView { VStack(spacing:26) { SkyGlowPanel(park:park,comparison:DebugScenario.text("-nyx-glow-compare") == "city" ? .city : .here); Panel { ViewingSpots(park:park) } }.padding(24) }.defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) } ?? .top).background(NightBackground(park:park,night:model.tonight(park))).navigationTitle(park.shortName).navigationBarTitleDisplayMode(.inline) } }
        case "article": EssayView(essay:Essay(rawValue:DebugScenario.state ?? "") ?? .darkness)
        // Where to stay for one park (`-nyx-park`; `-nyx-state live` loads campgrounds), and From home
        // tonight for the starting point (`-nyx-place "Chicago, IL"`, `-nyx-date`).
        case "stay": if let park=model.home { ScrollView { WhereToStayPanel(park:park).padding(24) }.background(NightBackground(park:park,night:model.tonight(park))).navigationTitle(park.shortName).navigationBarTitleDisplayMode(.inline) }
        case "from-home": if let origin=HomeSky.origin(location:nil,place:model.homePlace,park:model.home) { ScrollView { FromHomePanel(origin:origin,now:model.today).padding(24) }.background(NightBackground()).navigationTitle("Tonight").navigationBarTitleDisplayMode(.inline) }
        case "ask": GuideView(mode:.planning)
        // Ask Nyx's "Looked up" block, worded by the tools as they word it (the model is often absent on a simulator).
        case "lookups": let lookup=NightLookup(parks:model.parks,forecasts:[:],now:model.present)
            ScrollView { GuideLookups(lines:[lookup.bestNightsLookup(park:"Arches",from:"2026-10-31",nights:30),lookup.whatsUpLookup(park:"Arches",on:"2026-10-31"),lookup.parksNearLookup(park:"Joshua Tree",radius:200)]).padding(24) }.background(NightBackground())
        case "widgets": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:false)).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "widgets-large": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),large:true).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "snippet": DebugSnippetView().task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        // About the data with the clearly labelled DEBUG luminance fixture (no real MetricKit report in the simulator).
        case "metric": if DebugScenario.state=="privacy" { PrivacyView() } else { AboutDataView() }
        case "widgets-xl": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),extraLarge:true).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        // 1.1 platform features: inline, the Moon, a closure line, a widget set to one park; iPad's portrait extra-large.
        case "widgets-new": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),newer:true,moon:MoonEntry(date:.now,park:model.home,nightVision:false)).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "widgets-xl-portrait": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),portrait:true).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "widgets-step": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),stepped:true).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "widgets-step-large": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),steppedLarge:true).task { await model.refreshForecasts(watching:model.home.map { [$0] } ?? []) }
        case "widgets-empty": WidgetReviewView(entry:TonightEntry(date:.now,night:nil,nightVision:false))
        case "widgets-notes": WidgetReviewView(entry:DebugPlatform.widgetEntry(model,large:true),notes:true)
        case "skyarc": if let park=model.home { ScrollView { Panel { SkyArc(night:model.night(park),core:model.whatsUp(model.night(park)).core) }.padding(24) }.background(NightBackground(park:park,night:model.tonight(park))) }
        case "whatsup": if let park=model.home { ScrollView { Panel { WhatsUpPanel(whatsUp:model.whatsUp(model.night(park)),park:park,notes:model.skyNotes(model.night(park))) }.padding(24) }.background(NightBackground(park:park,night:model.tonight(park))) }
        // The next meteor shower in reach (`-nyx-date`, `-nyx-place`, `-nyx-state offline | closure | danger | loading`):
        // `-nyx-from zion` as opened from that park's page, `-nyx-shower PER` for one shower by its code.
        case "shower": NavigationStack { ShowerPage(only:DebugScenario.text("-nyx-shower"),from:DebugScenario.text("-nyx-from").flatMap(model.park)) }
        case "gauge": DebugGaugeSweep()
        case "river": if let park=model.home { let nights=DebugScenario.state=="empty" ? [] : model.nights(park,from:model.tonight(park),count:30); ScrollView { Panel { DebugRiverHost(nights:nights,start:model.tonight(park),outlooks:model.outlooks(nights),markers:model.markers(nights)) }.padding(24) }.background(NightBackground()).task { await model.refreshForecasts(watching:[park]) } }
        case "location-explainer": PermissionExplainer(symbol:"location",title:"Find dark places near you",message:"Nyx compares distances on this iPhone. Your location is never sent to a service.",action:"Use my location") {}
        case "notification-explainer": PermissionExplainer(symbol:"bell",title:"A reminder before a very dark night",message:LocalizedStringKey(String("Local reminders use complete cloud forecasts. They are estimates, not confirmations of access.")),action:"Enable reminders") {}
        case "loader": ConstellationLoader().frame(maxWidth:.infinity,maxHeight:.infinity).background(NightBackground())
        case "field","field-compass": if let park=model.home { DebugField(park:park,model:model,compass:screen=="field-compass") }
        case "live-activity": if let park=model.home { FieldActivityReview(night:model.night(park)) }
        case "alarm-explainer": PermissionExplainer(symbol:"alarm",title:"An alarm for the sky",message:"Nyx can set an alarm on this iPhone for a moment in the night, like the Milky Way's core rising, so you can rest until the sky is ready. Alarms ring through Silent and Focus. Nothing leaves this phone.",action:"Allow alarms") {}
        case "share": if let park=model.home { ShareCardReview(park:park,daysAhead:Int(DebugScenario.number("-nyx-share-night") ?? 0)) }
        case "listen": if let park=model.home { ScrollView { Panel { NightListenView(night:model.night(park),expanded:true) }.padding(24) }.background(NightBackground(park:park,night:model.tonight(park))).navigationTitle(park.shortName).navigationBarTitleDisplayMode(.inline) }
        case "accessibility": SoundAndTouchView()
        // The Assistive Access scene's root, for captures (the simulator cannot switch Assistive Access on),
        // with that scene's own palette and red (the brighter one); the root's filter skips these routes.
        case "assistive": AssistiveHome().modifier(AssistiveReview(nightVision:palette.nightVision))
        case "assistive-tonight": AssistiveTonight().modifier(AssistiveReview(nightVision:palette.nightVision))
        case "assistive-saved": AssistiveSaved().modifier(AssistiveReview(nightVision:palette.nightVision))
        // Settings → Support → Diagnostics, with two illustrative reports (`-nyx-state empty` for none).
        case "diagnostics": DiagnosticsView(records:DebugScenario.state=="empty" ? [] : [DiagnosticRecord(id:"a",kind:.crash,received:.now-86_400,json:"{}"),DiagnosticRecord(id:"b",kind:.hang,received:.now-3*86_400,json:"{}")])
        // Delight: `trip` (`-nyx-state weekends`), `constellation` (`-nyx-state empty`), `recap`, `icons`, `first-light`.
        case "trip": TripPlannerView().navigationTitle("Nights I can go").navigationBarTitleDisplayMode(.inline)
        case "constellation": ScrollView { YourSkyPanel(nights:DebugScenario.state=="empty" ? [] : DebugJournal.nights(now:model.today)) { _ in }.padding(24) }.background(NightBackground()).navigationTitle("Journal").navigationBarTitleDisplayMode(.inline)
        case "recap": YearRecapView(nights:DebugJournal.nights(now:model.today))
        case "icons": AppIconPicker()
        case "first-light": if let park=model.home { FirstLightView(park:park,night:model.tonight(park),moment:FirstLightDebug.moment(park:park,model:model)) {} }
        // Store art (In-App Event media): the park's computed sky for the night alone, edge to edge,
        // a little brighter than behind text. Same stars, Milky Way, planets and radiant as every screen.
        case "sky": if let park=model.home { RealSky(park:park,night:model.tonight(park),twinkle:pow(Double(model.night(park).score.value)/100,2),strength:0.9).background(Color.black).ignoresSafeArea().toolbarVisibility(.hidden,for:.navigationBar) }
        // A name with no page says so: opening Tonight instead, a test or a capture would read the wrong screen.
        default: Text(verbatim:"No debug screen named \(screen)")
        }
        #else
        TonightView()
        #endif
    }
}
@MainActor enum DebugScreens {
    #if DEBUG
    /// A dusk sky over a dark ridge, drawn for the populated journal's cards: bright enough to tell
    /// from the black frame a card shows while its photo loads (the launch starfield is not).
    static func samplePhoto()->Data? {
        let size=CGSize(width:1200,height:900)
        let format=UIGraphicsImageRendererFormat(); format.scale=1
        return UIGraphicsImageRenderer(size:size,format:format).image { drawing in
            let context=drawing.cgContext
            let colors=[UIColor(red:0.04,green:0.06,blue:0.15,alpha:1).cgColor,UIColor(red:0.16,green:0.11,blue:0.31,alpha:1).cgColor,UIColor(red:1,green:0.71,blue:0.33,alpha:1).cgColor]
            if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,0.6,1]) {
                context.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:0,y:size.height),options:[])
            }
            UIColor(white:0.96,alpha:0.9).setFill()
            for star in 0..<90 { let x=Double((star*733)%1200), y=Double((star*389)%520); context.fillEllipse(in:CGRect(x:x,y:y,width:4,height:4)) }
            UIColor.black.setFill()
            let ridge=UIBezierPath(); ridge.move(to:CGPoint(x:0,y:900)); ridge.addLine(to:CGPoint(x:0,y:700))
            ridge.addLine(to:CGPoint(x:300,y:610)); ridge.addLine(to:CGPoint(x:520,y:690)); ridge.addLine(to:CGPoint(x:820,y:580)); ridge.addLine(to:CGPoint(x:1200,y:680)); ridge.addLine(to:CGPoint(x:1200,y:900)); ridge.fill()
        }.jpegData(compressionQuality:0.9)
    }
    #endif
    #if DEBUG
    private static var followed=false
    #endif
    /// `-nyx-links` (`DebugScenario.linkSteps`): each step in turn, with nothing between two of them but `wait`.
    /// Once a launch, in a task of its own: field mode covers the whole window, which cancels the root's first
    /// task and starts it again as the cover closes, and the steps were cut short and played over and over.
    static func follow(_ steps:[String],commands:SceneCommands,close:@escaping @MainActor ()->Void,open:@escaping @MainActor (URL)->Void) async {
        #if DEBUG
        guard !steps.isEmpty, !followed else { return }
        followed=true
        await Task { @MainActor in
            try? await Task.sleep(for:.seconds(1))
            for step in steps {
                switch step {
                case "wait": try? await Task.sleep(for:.seconds(2))
                case "close": close()
                case "settings": commands.ask(.settings)
                // Something stands over the first page the window shows (a draft, the calendar's editor), opened by hand.
                case "above": while commands.topController?.presentingViewController?.presentingViewController == nil { try? await Task.sleep(for:.milliseconds(200)) }
                default: if let url=URL(string:step) { open(url) }
                }
            }
        }.value
        #endif
    }
    /// Once the root's first task runs: the fixtures a capture asked for.
    static func launch(model:PlanModel,context:ModelContext,commands:SceneCommands) {
        #if DEBUG
        DebugFollowing.install(model)
        DebugHeaderExport.runIfRequested(model)
        DebugPromoExport.runIfRequested(model)
        // `-nyx-journal-revisit`: leave the Journal after 5 s and come back a second later, so a
        // capture can show that the figures do not draw themselves again.
        if DebugScenario.isEnabled("journal-revisit") {
            Task { try? await Task.sleep(for:.seconds(5)); commands.tab = .tonight; try? await Task.sleep(for:.seconds(1)); commands.tab = .journal }
        }
        // `-nyx-seed-spot`: one saved spot in the capture's own store (with `-nyx-open-window pin:…aa`, its
        // page in a window of its own), so deleting a spot from its own window can be run for real. Only with a
        // `-nyx-screen`, whose store is in memory.
        if DebugScenario.isEnabled("seed-spot"), DebugScenario.screen != nil {
            context.insert(SavedSpot(id:"pin:00000000-0000-4000-8000-0000000000aa",name:"Pullout off Pinto Basin Road",latitude:33.92,longitude:-115.93,
                                     timeZoneID:"America/Los_Angeles",countryCode:"US",region:"California"))
            try? context.save()
        }
        if DebugScenario.state=="populated" {
            // Illustrative sessions so store captures show a lived-in journal, written in the capture's language
            // (sample text only; DEBUG never adds catalog keys).
            let es=Bundle.main.preferredLocalizations.first=="es"
            let day:TimeInterval=86_400
            let latest=JournalEntry(date:.now,parkID:model.homeID,notes:es ? "La Vía Láctea se extendía sobre la cresta. Una hora tranquila bajo las estrellas." : "The Milky Way stretched above the ridge. A quiet hour under the stars.")
            let oldest=JournalEntry(date:.now-81*day,parkID:"deva",observedBortle:2,notes:es ? "Viento tibio desde las dunas. El núcleo galáctico colgaba bajo en el sur." : "Warm wind off the dunes. The galactic core hung low in the south.")
            context.insert(latest)
            context.insert(oldest)
            // A photo and its card thumbnail, as the editor saves them, so the first and last cards show one
            // (the last at the foot of the list with `-nyx-bottom`).
            if let image=samplePhoto(), let photo=PhotoScaling.jpeg(image,maxPixels:2400) {
                for entry in [latest,oldest] { entry.photos=[photo]; entry.setThumbnail(PhotoScaling.jpeg(photo,maxPixels:900),in:context) }
            }
            context.insert(JournalEntry(date:.now-24*day,parkID:"grba",observedBortle:1,notes:es ? "Sin Luna. Había tantas estrellas que costaba encontrar las constelaciones." : "No moon. The sky was so full of stars the constellations were hard to find."))
            context.insert(JournalEntry(date:.now-52*day,parkID:"brca",observedBortle:2,notes:es ? "Programa de astronomía con guardaparques. Saturno en un telescopio, con anillos y todo." : "Ranger astronomy program. Saturn through a telescope, rings and all."))
            context.insert(SavedPark(parkID:model.homeID))
            try? context.save()
            // `-nyx-star-new 4`: one more night recorded that many seconds in, as a save from the editor
            // would, so the real arrival path (watcher, constellation, spring) can be captured mid-flight.
            if let delay=DebugScenario.number("-nyx-star-new") {
                Task { try? await Task.sleep(for:.seconds(delay)); context.insert(JournalEntry(date:.now-10*day,parkID:"arch",observedBortle:2,notes:"")); try? context.save() }
            }
        }
        #endif
    }
}
extension View {
    /// iPad window captures (`-nyx-narrow`, `-nyx-window`, `-nyx-open-window`); the view itself in Release.
    @ViewBuilder func debugWindows()->some View {
        #if DEBUG
        modifier(DebugWindow()).modifier(DebugOpenParkWindow())
        #else
        self
        #endif
    }
}

/// The moment first light shows in DEBUG scenarios: two hours into true darkness tonight.
enum FirstLightDebug {
    @MainActor static func moment(park:Park,model:PlanModel)->Date {
        let sky=model.night(park).sky
        return (sky.darkStart ?? sky.evening.addingTimeInterval(10*3600)).addingTimeInterval(2*3600)
    }
}
/// DEBUG captures: `-nyx-ax5` and `-nyx-bold`, on the root and on the full-screen sky (a cover does not inherit them).
struct DebugTypeSize: ViewModifier {
    @ViewBuilder func body(content:Content)->some View {
        #if DEBUG
        // `-nyx-bold` stands in for Bold Text, which the simulator cannot switch from the command line.
        // The environment value alone reaches the palette's strokes but no glyph: text is set bold by the
        // window scene's trait, as the system setting sets it, so the scene is told too.
        let sized=DebugScenario.isEnabled("ax5") ? AnyView(content.dynamicTypeSize(.accessibility5)) : AnyView(content)
        if DebugScenario.isEnabled("bold") { sized.environment(\.legibilityWeight,.bold).onAppear { Self.boldScenes() } } else { sized }
        #else
        // Release: both switches are always off, so the app's root is never type-erased.
        content
        #endif
    }
    #if DEBUG
    /// Bold Text for every connected window scene: its windows, sheets and covers alike.
    private static func boldScenes() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes where scene.traitCollection.legibilityWeight != .bold {
            scene.traitOverrides.legibilityWeight = .bold
        }
    }
    #endif
}
#if DEBUG
/// iPad screenshot scenarios: `-nyx-narrow` draws the app in a 390-point compact column, as in a
/// narrow window beside another app. (Landscape: `ScreenshotTests` turns the simulator.)
private struct DebugWindow: ViewModifier {
    /// The simulated window's origin on screen, for the stand-in fold (`debugWindowOrigin`).
    @State private var origin:CGPoint?
    @ViewBuilder func body(content:Content)->some View {
        if DebugScenario.isEnabled("narrow") {
            content.environment(\.horizontalSizeClass,.compact).frame(maxWidth:390).frame(maxWidth:.infinity).background(Color(white:0.12).ignoresSafeArea())
        } else if let window=DebugScenario.window {
            // iPhone Duo's inner display on an iPad simulator: regular both ways, at the display's size.
            content.environment(\.horizontalSizeClass,.regular).environment(\.verticalSizeClass,.regular)
                .environment(\.debugWindowOrigin,origin).frame(width:window.width,height:window.height).clipped()
                .onGeometryChange(for:CGPoint.self) { $0.frame(in:.global).origin } action:{ origin=$0 }
                .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(white:0.12).ignoresSafeArea()).background(RaisedWindow())
        } else { content }
    }
}
/// The system raises a window that does not fill the screen, which turns its own backgrounds from black to a dark grey:
/// `-nyx-window` does the same, so a capture shows what such a window shows.
private struct RaisedWindow: UIViewRepresentable {
    final class Raiser: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); window?.traitOverrides.userInterfaceLevel = .elevated }
    }
    func makeUIView(context:Context)->Raiser { Raiser() }
    func updateUIView(_ view:Raiser,context:Context) {}
}
/// DEBUG captures: `-nyx-open-window deva` opens that park in a window of its own once the app is
/// up, as "Open in New Window" would.
private struct DebugOpenParkWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var multipleWindows
    func body(content:Content)->some View {
        content.task {
            guard multipleWindows, let id=DebugScenario.text("-nyx-open-window") else { return }
            try? await Task.sleep(for:.seconds(2))
            openWindow(value:ParkWindow(parkID:id))
        }
    }
}
/// The `assistive*` capture routes: the Assistive Access scene's palette (high contrast) and its own
/// night-vision filter with that palette's brighter red, as `AssistiveAccessRoot` applies them.
private struct AssistiveReview: ViewModifier {
    let nightVision: Bool
    func body(content:Content)->some View {
        let palette=NyxPalette(nightVision:nightVision,highContrast:true)
        return content.environment(\.nyx,palette).modifier(NightVisionFilter(enabled:nightVision,red:palette.red))
    }
}
#endif
