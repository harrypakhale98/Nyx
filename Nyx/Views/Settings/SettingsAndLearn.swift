import SwiftUI
import SwiftData

struct SettingsView:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    @AppStorage(NightLook.nightVisionKey,store:SharedSettings.defaults) private var nightVision=false
    @AppStorage(NightTint.key,store:SharedSettings.defaults) private var brighterRed=false
    @AppStorage(NightVisionMode.atDuskKey,store:SharedSettings.defaults) private var atDusk=false
    @AppStorage("notificationsEnabled") private var notifications=false
    @AppStorage("showerReminders") private var showerReminders=true
    @State private var explainNotifications=false
    @State private var permissionMessage:String?
    @State private var replay=false
    @Query private var saved:[SavedPark]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.nyxAccess) private var access
    @Environment(\.dynamicTypeSize) private var typeSize
    private var reduceTransparency: Bool { access.reduceTransparency }
    var body:some View {
        // Open to the night, as a page's sections are: no indigo cards, a hairline between rows, serif
        // headings in starlight. Each note sits inside its control, so VoiceOver reads it with the switch.
        Form {
            Section {
                // Off, On or At dusk; the toolbar's switch and Control Center still turn it either way. The whole
                // row opens the choice, its value beside the words as a switch sits beside its words (at
                // accessibility sizes under them, from the same leading edge): the menu picker's own button
                // set its value under a two-line label, indented from it.
                Menu {
                    Picker(selection:Binding(get:{ mode },set:{ NightVisionDusk.choose($0,model:model) })) {
                        ForEach(NightVisionMode.allCases) { Text($0.title).tag($0) }
                    } label:{ Text("Night vision") }
                } label:{
                    let value=HStack(spacing:4) {
                        Text(mode.title)
                        Image(systemName:"chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
                    }.foregroundStyle(palette.muted)
                    let layout=typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:6)) : AnyLayout(HStackLayout(alignment:.center,spacing:12))
                    layout { titled("Night vision",note:nightVisionNote).frame(maxWidth:.infinity,alignment:.leading); value }
                        .multilineTextAlignment(.leading).foregroundStyle(palette.ink).contentShape(Rectangle())
                }
                // The toolbar switch's own names (`NightVisionToggle`), so Voice Control answers the same way in both places.
                .accessibilityInputLabels([Text("Night vision"),Text("Red light"),Text("Red screen"),Text("Flashlight")])
                Toggle(isOn:$brighterRed) { titled("Brighter red",note:"A lighter red for brighter surroundings or tired eyes. Increase Contrast turns it on too.") }
                    .tint(palette.controlTint).ruleUnderSwitch().accessibilityInputLabels([Text("Brighter red")])
                NavigationLink { WholePhoneRedView() } label:{ titled("Red light for the whole iPhone",note:"Menus, the keyboard and other apps stay bright. iOS can turn every screen red.") }
                    .accessibilityInputLabels([Text("Red light for the whole iPhone"),Text("Color filters")])
            } header:{ FormHeading("At night") }.openRows(palette)
            Section {
                Toggle(isOn:Binding(get:{notifications},set:{ value in if value { explainNotifications=true } else { notifications=false;Task { await NotificationScheduler().remove() } } })) {
                    titled("Promising-night reminders",note:"A local reminder when a park, place or spot you save has a night of 90 or higher. Forecasts can change.")
                }.tint(palette.controlTint).ruleUnderSwitch().accessibilityInputLabels([Text("Promising-night reminders")])
                if notifications {
                    Toggle(isOn:$showerReminders) { titled("Meteor shower peaks",note:"When a major shower peaks at a place you save, with the Moon down. At most one a night.") }
                        .tint(palette.controlTint).ruleUnderSwitch().accessibilityInputLabels([Text("Meteor shower peaks")])
                }
                if let permissionMessage { Text(permissionMessage).font(.footnote).fixedSize(horizontal:false,vertical:true) }
                if let left=NotificationScheduler.withoutReminders(saved.compactMap { model.park($0.parkID) }) {
                    Text(left).font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                }
            } header:{ FormHeading("Reminders") }.openRows(palette)
            Section { NavigationLink("App icon") { AppIconPicker() } } header:{ FormHeading("Appearance") }.openRows(palette)
            Section {
                NavigationLink { SoundAndTouchView() } label:{ titled("Sound and touch",note:"Hear a night, feel the Moon's phase, and see how Nyx adapts to your settings.") }
                    .accessibilityInputLabels([Text("Sound and touch")])
            } header:{ FormHeading("Accessibility") }.openRows(palette)
            Section {
                // The data switches live on the privacy page; the row says so, since they decide what Nyx can show.
                NavigationLink { PrivacyView() } label:{ titled("Your privacy",note:"What Nyx asks the internet for, each with its own switch.") }
                    .accessibilityInputLabels([Text("Your privacy")])
                NavigationLink("About the data") { AboutDataView() }
            } header:{ FormHeading("Privacy and data") }.openRows(palette)
            Section {
                NavigationLink { LearnView() } label:{ titled("Learn about the night sky",note:"Short essays on the darkness score, the Milky Way, meteors and staying safe.") }
                    .accessibilityInputLabels([Text("Learn about the night sky"),Text("Learn")])
            } header:{ FormHeading("About the sky") }.openRows(palette)
            Section {
                if let url=SupportLink.privacyPolicy { Link(destination:url) { ExternalRow(title:"Privacy policy") }.accessibilityHint("Opens the policy in Safari.") }
                if let url=SupportLink.support { Link(destination:url) { ExternalRow(title:"Support and contact") }.accessibilityHint("Opens the support page in Safari.") }
                if let url=SupportLink.email { Link(destination:url) { ExternalRow(title:"Email the developer",web:false) }.accessibilityHint("Opens a new email in Mail.") }
                if let url=SupportLink.review { Link(destination:url) { ExternalRow(title:"Rate Nyx",web:false) }.accessibilityHint("Opens Nyx in the App Store.") }
                NavigationLink("Credits") { CreditsView() }
                NavigationLink("Diagnostics") { DiagnosticsView() }
                Button("Replay the introduction") { replay=true }
                LabeledContent("Version",value:Self.version)
            } header:{ FormHeading("Support") }.openRows(palette)
        }
            // Veiled more under Reduce Transparency or Increase Contrast, so no star sits behind a word.
            .nightForm(veil:reduceTransparency || palette.highContrast ? 0.85 : 0.65)
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented:$explainNotifications) { RemindersExplainer { granted in
                notifications=granted; permissionMessage=granted ? nil : String(localized:"Reminders are off. You can turn them on in iPhone Settings.")
            }.nyxPresentation() }
            .sheet(isPresented:$replay) { OnboardingView { replay=false }.nyxPresentation() }
            .task { await syncPermission() }
            .onChange(of:scenePhase) { _,phase in if phase == .active { Task { await syncPermission() } } }
    }
    /// Read from both stored keys, so a turn in the toolbar or Control Center shows here at once.
    private var mode:NightVisionMode { atDusk ? .dusk : nightVision ? .on : .off }
    /// What night vision does under the choice. At dusk names the place it follows, says what a turn
    /// by hand does, and says so plainly where no dusk comes today (the midnight Sun, polar night).
    private var nightVisionNote:Text {
        guard mode == .dusk, let place=NightVisionDusk.place(model) else {
            return Text("A red palette that keeps your eyes adapted to the dark. Lower the screen brightness too.")
        }
        if NightVisionDusk.plan(model)?.polar == true {
            if let name=place.name { return Text("No dusk or dawn at \(name) today, so night vision stays as you set it.") }
            return Text("No dusk or dawn where you are today, so night vision stays as you set it.")
        }
        // Only while Nyx is open: widgets and Control Center catch up the next time it is.
        if let name=place.name { return Text("Red from dusk to dawn at \(name) while Nyx is open. Turned by hand, it holds until the next dusk or dawn.") }
        return Text("Red from dusk to dawn where you are while Nyx is open. Turned by hand, it holds until the next dusk or dawn.")
    }
    /// A row's name with its one quiet line beneath.
    private func titled(_ title:LocalizedStringKey,note:LocalizedStringKey)->some View { titled(title,note:Text(note)) }
    private func titled(_ title:LocalizedStringKey,note:Text)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title)
            note.font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        }.padding(.vertical,4)
    }
    /// "1.1 (8)": the version and build, from the bundle.
    static var version:String {
        let short=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }
    /// If reminders were turned off in iPhone Settings, say so instead of showing a switch that lies.
    private func syncPermission() async {
        guard notifications, DebugScenario.screen == nil, !(await SystemNotifications().authorized()) else { return }
        notifications=false
        permissionMessage=String(localized:"Notifications for Nyx are off in iPhone Settings. Turn them on there, then switch reminders back on.")
    }
}

/// The in-context explainer before iOS asks about notifications: from Settings, and the first time
/// a park is saved. `decided` hears whether iOS allowed them.
struct RemindersExplainer:View {
    @Environment(\.dismiss) private var dismiss
    let decided:(Bool)->Void
    var body:some View {
        PermissionExplainer(symbol:"bell",title:"A reminder before a very dark night",message:"Nyx can remind you the evening before a night of 90 or higher at a place you save. It does this only with a full cloud forecast, up to five days ahead, and at most once a week for each place. It can also remind you of a major meteor shower. Reminders stay on this iPhone. They are estimates, not promises of clear skies or open roads.",action:"Turn on reminders") {
            dismiss()
            Task { decided(await NotificationScheduler().requestAuthorization()) }
        }
    }
}
/// Settings › Accessibility › Sound and touch: what the non-visual features do, each with a way to try it.
/// Night vision reddens what Nyx draws; menus, the keyboard, alerts and other apps are drawn by iOS
/// and stay bright. iOS's own Color Filters can tint every screen, and the Accessibility Shortcut
/// switches it with a triple-click, which Nyx can neither set nor read: so the steps, said once. The
/// button is the side button, the top button on an iPad, or the Home button where there is one
/// (`device_strings.py` gives the iPad its own words).
struct WholePhoneRedView:View {
    @Environment(\.nyx) private var palette
    var body:some View {
        Form {
            Section {
                Text("Night vision turns what Nyx draws red. Menus, the keyboard, alerts and other apps come from iOS and stay bright. iOS can tint the whole screen instead.")
            }.openRows(palette)
            Section {
                ForEach(Array(steps.enumerated()),id:\.offset) { index,step in
                    HStack(alignment:.firstTextBaseline,spacing:12) {
                        Text(index+1,format:.number).font(.system(.body,design:.serif)).foregroundStyle(palette.muted).monospacedDigit().accessibilityHidden(true)
                        Text(step).fixedSize(horizontal:false,vertical:true)
                    }.accessibilityElement(children:.combine)
                }
            } header:{ FormHeading("Set it up once") }.openRows(palette)
            Section {
                Text("Triple-click the side button to turn the red on and off, or the Home button on an iPhone that has one. Turn the brightness down too.").foregroundStyle(palette.muted)
            }.openRows(palette)
        }.nightForm().navigationTitle("Red light").navigationBarTitleDisplayMode(.inline)
    }
    private var steps:[String] {[
        String(localized:"Open Settings › Accessibility › Display & Text Size › Color Filters."),
        String(localized:"Turn on Color Filters and choose Color Tint. Set Intensity and Hue all the way to the right."),
        String(localized:"Back in Accessibility, open Accessibility Shortcut and choose Color Filters.")
    ]}
}
struct SoundAndTouchView:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    @AppStorage(MoonHaptics.settingKey) private var moonHaptics=true
    private var listener:NightListener { .shared }
    var body:some View {
        Form {
            Section {
                Text("Under the shape of the night on a park's page, Nyx can play that night as twelve seconds of sound, from sunset to sunrise.")
                Text(NightSonification.key).foregroundStyle(palette.muted)
                if let park=model.home {
                    Button { if listener.isPlaying { listener.stop() } else { listener.play(NightSonification(park:park,sky:model.night(park).sky)) } } label:{
                        HStack(alignment:.firstTextBaseline,spacing:12) {
                            Image(systemName:listener.isPlaying ? "stop.fill" : "waveform").accessibilityHidden(true)
                            Text(listener.isPlaying ? String(localized:"Stop listening") : String(localized:"Play tonight at \(park.shortName)")).fixedSize(horizontal:false,vertical:true)
                        }.foregroundStyle(palette.ink).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.accessibilityInputLabels([Text("Play"),Text("Listen"),Text("Stop")])
                }
                Text("It plays even when your iPhone is set to silent, because you asked for it, and other audio lowers while it plays. A transcript is always beside the button.").font(.caption).foregroundStyle(palette.muted)
            } header:{ FormHeading("Listen to a night") }.openRows(palette)
            Section {
                if MoonHaptics.supported {
                    Toggle("Moon texture on the time river",isOn:$moonHaptics).tint(palette.controlTint).ruleUnderSwitch()
                    Text("A new moon is a few sharp, sparse taps. As it fills, the taps soften over a broad hum, until a full moon is one wide swell. A waxing Moon swells across the pattern; a waning one fades. Each night's tick on the river is firmer and crisper as its score rises.").foregroundStyle(palette.muted)
                    if moonHaptics {
                        ForEach([(String(localized:"Feel a new moon"),0.0),(String(localized:"Feel a half moon"),0.5),(String(localized:"Feel a full moon"),1.0)],id:\.0) { title,lit in
                            Button(title) { MoonHaptics.shared.play(.moon(illumination:lit,waxing:true)) }.foregroundStyle(palette.ink)
                        }
                        // The whole night in the hand, at the starting park.
                        if let park=model.home { FeelTonightView(night:model.night(park)) }
                    }
                } else {
                    Text("This device has no Taptic Engine, so Nyx keeps its simple ticks. The Moon's phase is always written beside it.").foregroundStyle(palette.muted)
                }
            } header:{ FormHeading("Feel the Moon") }.openRows(palette)
            Section {
                Text("The time river, each calendar month and the shape of the night offer an audio graph: choose Audio Graph in the rotor to hear the nights rise and fall as a tone.")
                Text("VoiceOver rotors jump straight to what matters: Best nights and the best stretch in Plan, Closures and Pristine nights in Parks, Milestones in field mode. On the time river, actions go to the best night and feel the Moon.").foregroundStyle(palette.muted)
            } header:{ FormHeading("With VoiceOver") }.openRows(palette)
            Section {
                Text("With Differentiate Without Color, Excellent and Pristine nights are drawn as small stars, the river's best nights are marked with a triangle, moonlit hours are hatched and past nights are struck through.")
                Text("Reduce Highlighting Effects dims the glows, halos and the Milky Way and keeps the shooting star away. Prefer Cross-Fade Transitions replaces the zoom and the month slide in Plan. When iOS asks apps to use less, the sky holds still.").foregroundStyle(palette.muted)
            } header:{ FormHeading("Your display settings") }.openRows(palette)
        }.nightForm().navigationTitle("Sound and touch").navigationBarTitleDisplayMode(.inline)
            .onDisappear { listener.stop() }
    }
}
struct PrivacyView:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    var body:some View {
        @Bindable var model=model
        ScrollViewReader { proxy in Form {
            Section {
                Text("Nyx has no account, no ads, no tracking. Your journal never leaves this phone.").font(.system(.title3,design:.serif))
                Text("Saved places, journal entries and selected photos are stored on this iPhone. iCloud sync is not used. Your device backup settings may include app data.")
                Text("Nyx is free, with no purchases and no subscriptions.")
                // 2.0: saved spots are the one place of the person's own that a request carries; what the
                // person looks at (a park's programs, a region abroad) is said here too, not only below.
                Text("Nyx never sends where you are. A spot you save is sent only as its position, rounded to about \(SpotForecast.roundingDistance()), for its cloud forecast; you can turn that off below. Opening a U.S. park's page asks for that park's ranger programs, and places abroad are asked about by whole regions, never one at a time.")
            }.openRows(palette)
            Section {
                Toggle("Cloud forecasts",isOn:$model.weatherEnabled).tint(palette.controlTint).ruleUnderSwitch().id("clouds")
                Text("Requests go to api.open-meteo.com for all \(model.parks.count) U.S. national parks together, up to 50 in each request: clouds, three forecast models for comparison, cloud layers, temperature, dew point, wind, visibility, the chance of rain, the weather (such as fog or thunderstorms) and water vapor. They use only public coordinates for each park (its main viewing spot, or a visitor center or the park itself where no spot is named), so they never reveal your location or which parks are near you. The service receives network information such as your IP address.").font(.caption).foregroundStyle(palette.muted)
                // Haleakalā scores from its summit's cloud layers, which may be asked for before any park page opens.
                Text("The cloud layers above Haleakalā's summit may also be asked for on their own, with that park's coordinates only: the same request in every copy of Nyx.").font(.caption).foregroundStyle(palette.muted)
                // The world catalogue: asked for by whole 10° squares, never one place.
                Text("The parks and dark-sky places beyond the U.S. national parks are never asked about one at a time. The world is divided into squares of 10° of latitude and longitude, and a request carries the public coordinates of every listed place in one square, at most 1,000; squares with only a few places are asked about together. The service can tell which part of the world interests you, a region about the size of a country, but never the place you look at or where you are.").font(.caption).foregroundStyle(palette.muted)
                // Saved spots: the one request that carries a place the person chose, so it says exactly what it sends.
                // Shown off while every cloud forecast is off, since nothing is sent; the choice itself is kept for when they return.
                Toggle("Clouds at your saved spots",isOn:Binding(get:{ model.weatherEnabled && model.spotForecastsEnabled },set:{ model.spotForecastsEnabled=$0 })).tint(palette.controlTint).ruleUnderSwitch().disabled(!model.weatherEnabled)
                Text("For each spot you save, Nyx asks api.open-meteo.com for its clouds with the spot's coordinates rounded to 0.1°, about \(SpotForecast.roundingDistance()). The service learns roughly where your spots are, never the exact point and never their names. Spots are asked about in a request of their own, never mixed with the parks. Your current location is sent only if you save it as a spot. With this off, nothing is sent for spots: they keep their last forecast, then use their usual clouds. The service receives network information such as your IP address.").font(.caption).foregroundStyle(palette.muted)
                Toggle("Smoke and haze",isOn:$model.smokeEnabled).tint(palette.controlTint).ruleUnderSwitch()
                Text("Requests go to air-quality-api.open-meteo.com, the same provider's air-quality service, for all \(model.parks.count) U.S. national parks together, up to 50 in each request, using only the same public coordinates as the cloud forecasts. Parks and dark-sky places elsewhere are asked about by the same whole squares as their clouds, once you have opened one of their pages. It returns the CAMS aerosol and dust forecast that warns when smoke, dust or haze will hide faint stars. Nothing is asked about smoke at saved spots. The service receives network information such as your IP address.").font(.caption).foregroundStyle(palette.muted)
                Toggle("Aurora forecast",isOn:$model.auroraEnabled).tint(palette.controlTint).ruleUnderSwitch()
                Text("Nyx asks services.swpc.noaa.gov, the U.S. Space Weather Prediction Center at NOAA, for its forecast of geomagnetic activity (the Kp index) for the next three days: one file for the whole world, at most every three hours, or every hour when you pull to refresh. The request names no place and nothing about you. The service receives network information such as your IP address.").font(.caption).foregroundStyle(palette.muted)
                Toggle("Park alerts and programs",isOn:$model.npsEnabled).tint(palette.controlTint).ruleUnderSwitch().id("alerts")
                Text("Alerts for all \(model.parks.count) U.S. national parks arrive in one request to developer.nps.gov, so it never reveals which parks are near you. It is sent at most every six hours, or when you pull to refresh, but never within ten minutes of the last alerts, except right after you save or remove a key of your own. Nothing is asked about any other place. Ranger programs are requested only for a park whose page you open. Campgrounds for all \(model.parks.count) parks arrive in one request, at most once a week, the first time a park's Where to stay appears; it names every park and nothing about you. Your coordinates are never sent. The service receives network information such as your IP address.").font(.caption).foregroundStyle(palette.muted)
                // Every pace above is counted from the last request that worked (`ParkStore.retryable`, `AuroraService`).
                Text("Each pace above follows a request that worked. After one that fails, Nyx may ask again sooner, at the next refresh or an hour later.").font(.caption).foregroundStyle(palette.muted).id("paces")
            } header:{ FormHeading("Optional data updates") }.openRows(palette)
            Section { NPSKeyField();ForecastRequestsToday() } header:{ FormHeading("Advanced") }.openRows(palette)
            Section {
                Text("iOS reports how Nyx performs, including how bright its screen was, through MetricKit about once a day. Nyx keeps only the last screen brightness, to show here and in About the data. It is never sent anywhere.")
                Group {
                    if let reading=LuminanceProof.current { Text(reading.sentence) }
                    else { Text("No report from iOS yet. The first usually arrives about a day after you start using Nyx.").foregroundStyle(palette.muted) }
                }.id(Self.measuredID)
            } header:{ FormHeading("Measured on this iPhone") }.openRows(palette)
            Section {
                Text("Turning cloud forecasts off stops new requests. The last forecast stays on this device and counts less as it ages, then a place's usual clouds take over. Turning smoke and haze off removes the smoke forecast, and scores say smoke is not counted. Turning park alerts and programs off stops new requests; closures already here stay beside the score. Turning the aurora forecast off removes it from this device. Moon, twilight, Plan, saved places and the journal work offline.")
                // Every use of location, as the purpose string iOS shows lists them.
                Text("Location is used only while you use Nyx: to measure distances, for the sky at your starting point and a trip's starting point, to notice in the evening that you are at a U.S. national park, to point the sky to true north, to turn night vision on at dusk where you are, and, only when you ask, to save where you stand as a spot. Where you are stays on this iPhone; a spot you save is sent only as its position, rounded to about \(SpotForecast.roundingDistance()).")
                Text("Photos are accessed only through the system photo picker. Reminders and alarms are local.")
                // Every use of motion: field mode's "Where to look" and Tonight's sky (`FieldMotion`), the drift of the stars and
                // the dial's glint (`MotionTilt`), and headphones that report how the head turns (`SkyBeacon`).
                Text("Nyx reads this iPhone's motion sensors to turn the sky to where you hold it, in field mode and in Tonight's sky, and to move the stars and the dial's light a little as you tilt it. In field mode, Sound can also follow how your head turns, through headphones that track motion, once you allow it. Motion is never recorded or sent.")
                Text("Links open only when you tap them, in Safari, Maps, Mail or the App Store: nps.gov pages, Recreation.gov campground reservations, Globe at Night, Open-Meteo and the Creative Commons license, a place's Wikidata page or official website, get-nyx.com, directions to a viewing spot or a saved spot, an email to the developer, and Nyx's App Store page. Nyx itself sends nothing to those sites.")
                // One night needs no access (`CalendarEditor`); several at once use the add-only access (`CalendarWriter`).
                Text("Adding one night to Calendar opens Calendar's own editor, where you choose and save it. Adding several nights at once, from the next six months, asks for add-only access: Nyx can add events, and never sees your calendar.")
                // An iPad never pairs with a watch.
                if WatchBridge.isAvailable {
                    Text("For Nyx on Apple Watch, this iPhone hands the watch your saved places, your starting point (a park or a town, never your location), the place Tonight shows, your night vision settings, which services are off, the latest cloud, smoke and aurora forecasts, the range of scores the forecast models allow, park closures and safety alerts, and pictures of the Moon. They go straight from one device to the other. The watch makes no network requests.")
                }
                Text("Crash reports that iOS gives Nyx stay on this iPhone, under Settings › Diagnostics, until you choose to share one.")
            }.openRows(palette)
        }.nightForm().navigationTitle("Your privacy").navigationBarTitleDisplayMode(.inline)
            .task {
                // DEBUG captures (`-nyx-screen metric -nyx-state privacy`): the screen's brightness reading in view;
                // `-nyx-privacy-row clouds | alerts` a network service's switch at the top, `paces` the line on retries.
                if let row=DebugScenario.text("-nyx-privacy-row") {
                    try? await Task.sleep(for:.seconds(1))
                    proxy.scrollTo(row,anchor:.top)
                }
                guard DebugScenario.screen=="metric" else { return }
                try? await Task.sleep(for:.seconds(1))
                proxy.scrollTo(Self.measuredID,anchor:.center)
            }
        }
    }
    private static let measuredID="measured"
}
struct AboutDataView:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:24) {
            Text("An honest view of the sky").font(.system(.largeTitle,design:.serif)).accessibilityAddTraits(.isHeader)
            block("The score in short","Four parts add up to 100: moonlight, clouds, sky glow and true darkness. The weakest part can hold the whole night down. The details follow.")
            // The score in three short blocks, the same facts as one: its parts, its caps, its order on a tie.
            block("The score","Moonlight contributes 40%, clouds 25%, sky glow (estimated) 20%, and true darkness 15%. Moonlight follows the Moon's phase and its height through true darkness (Krisciunas and Schaefer, 1991), so a low crescent costs less than a high gibbous moon. The four parts are added, then the weakest link caps the sum.")
            block("What caps a score","Clouds hold a night to 100 minus 0.9 points for each percent of cloud (overcast at most 10, half cloud 55). Sky glow holds a Bortle 3 park to 89, Bortle 4 to 84, Bortle 5 to 74, Bortle 6 to 59 and brighter skies to 39, so only Bortle 2 or darker can read Pristine. Heavy smoke or haze (aerosol optical depth 0.5 or more) holds a night to 59, and lighter smoke (0.25 to 0.5) to 74. Moonlight caps a night as well, at 100 minus 61 times the moonlight to the power of two thirds, so a full moon high through true darkness holds a night near 40, as a town's sky glow would, and a half moon up for the evening usually keeps a night out of Pristine. No true darkness caps a night below 40, and that cap lifts gradually over the first three hours of true darkness. The breakdown names the cap that applies.")
            block("When scores tie","Parks with darker skies in NASA's satellite night lights come first, then the night whose four parts add up to more before a cap, then more of true darkness with the Moon down, then longer true darkness, then closer agreement between the forecast models, then the surer forecast, then the earlier night.")
            // Shown only after iOS has delivered a real MetricKit report; nothing is estimated in its place.
            if let reading=LuminanceProof.current {
                VStack(alignment:.leading,spacing:10) {
                    Text("How dark Nyx keeps your screen").font(.system(.title2,design:.serif)).accessibilityAddTraits(.isHeader)
                    Text(reading.sentence).font(.body).lineSpacing(4).foregroundStyle(palette.ink)
                    Text("iOS measures the average brightness of the pixels Nyx draws (MetricKit's average pixel luminance: 0% is an all-black screen, 100% all white) and reports it about once a day. It is measured on this iPhone and never leaves it.").font(.body).lineSpacing(4).foregroundStyle(palette.muted)
                }
            }
            block("Moon and twilight","Solar timing uses NOAA approximations. Moonrise and moonset use a low-precision Meeus-style position. Checked against the U.S. Naval Observatory at parks from Alaska to American Samoa, they agree to within about a minute. When the Moon only skims the horizon in the far north, a brief set and rise can be off or missing. Sunrise, sunset and twilight agree to within a minute. Moon illumination corrects the mean 29.53-day cycle with the Moon's calculated position and is approximate. Terrain and atmospheric conditions can shift visible rise and set times. The Moon is drawn from NASA's lunar color map, lit from the Sun's real direction and tilted as it appears from the park at its highest point that night. Moon imagery: NASA's Scientific Visualization Studio (CGI Moon Kit); LRO LROC and LOLA teams.")
            block("Planets, the Milky Way and meteors","The Milky Way's bright center is taken as the direction of Sagittarius A*, counted as up once it is 10° clear of the horizon. Planets use Paul Schlyter's low-precision orbital elements and agree with a professional ephemeris to within about a degree from 2026 to 2032; brightness is given in words, because Mercury's can be off by more than half a magnitude. A planet is listed once it is 8° up in a sky dark enough for its brightness: civil twilight for Venus and Jupiter at their brightest, the Sun 9° down for planets brighter than magnitude 0, 12° down for the rest; Mercury fainter than magnitude 1.5 is left out. Rise, set and best times are found to within a minute of the model, but hills, trees and haze can shift what you see by a few minutes or more. Meteor showers come from the International Meteor Organization's 2026 and 2027 Meteor Shower Calendars (IMO, edited by Jürgen Rendtel): dates, radiants and published peak rates. For later years, Nyx works out each peak from the 2027 figures, so those times are estimates. Nyx estimates an hourly rate for one observer from the radiant's height, the Moon and the park's estimated sky brightness, shown as a range: the upper figure is what a trained observer could count, and casual watchers see about half. It is a rough guide, and real showers vary from year to year. Nyx plans for notable meteor showers, those with a published peak rate of 15 an hour or more: the next one, once its peak is within 45 days, or one you choose yourself, however far off. When no place in reach suits the next one, Nyx also names the first later one that has somewhere to go. For the next meteor shower, Nyx looks at the peak night and the nights just before and after it, and leaves out any with fewer than 10 meteors an hour expected. At each place it picks the best scored of the rest, or one up to 10 points lower, but only when that one should bring more meteors once clouds are counted. Places are then ranked by the score of the night picked, as in Best nights. Lunar eclipse times: Eclipse Predictions by Fred Espenak, NASA's GSFC. Nyx checks the Moon's height at the park itself and names the deepest stage you can see, so a Moon that rises during the partial phase is shown, not hidden. Satellites are counted as sunlit while the Sun is less than about 23° below the horizon, for a 550 km orbit overhead. The faintest-star figure is an estimate from the park's Bortle class, moonlight, twilight and haze. Aurora notes come from how far a place lies from Earth's magnetic pole, traced along the magnetic field itself with the International Geomagnetic Reference Field (IGRF-14), and appear only on nights dark enough to see one. For the next three nights, NOAA's Space Weather Prediction Center forecasts geomagnetic activity as the Kp index (0 to 9): when the highest Kp during true darkness puts the aurora's usual edge nearest the equator, near 66° minus twice the Kp of magnetic latitude (Kp 5 near 56°), at or beyond a place, What's up says aurora is possible there. Kp forecasts a day or more ahead often miss, and aurora comes and goes within a night. Highlights are worked out the same way as the planets: the Moon within 4° of a planet or two planets within 3° (said to the nearest degree, never closer than about 1°, since the planets are placed within about a degree), a full moon nearer than 360,000 km, Mercury or Venus within three days of its greatest distance from the Sun, the solstices, and the gegenschein, a faint glow opposite the Sun, under Bortle 3 or darker skies with the Moon down, at least 35° up and 25° from the Milky Way. Checked against NASA JPL's Horizons for 2026 to 2028. None of this changes the score.")
            block("Forecasts","Nyx asks Open-Meteo for forecasts 15 days ahead. The U.S. national parks are asked for together, up to 50 in each request, and each request carries only public coordinates for each park (its main viewing spot, or a visitor center or the park itself where no spot is named); parks and dark-sky places elsewhere are asked for by whole regions, and saved spots in a request of their own. Clouds are averaged over all the hours of true darkness; on nights without it, over sunset to sunrise, or the four hours around the Sun's lowest point under the midnight sun. A forecast counts in full up to about three days ahead of a night. From there to ten days it is eased toward the park's usual clouds, and these nights are marked as an early look; past ten days, or with no forecast, the usual clouds count alone, except at Haleakalā (below). Where a place has no usual clouds, an early look counts the forecast as it stands, and past ten days the score counts the Moon and darkness only. Where usual clouds are known, an old forecast is never dropped; it simply counts for less, so going offline cannot make a night look clearer than its clouds allow. A forecast with incomplete coverage of a night is not used. At Haleakalā, whose summit sits above the trade-wind inversion, the score counts mid and high cloud when that forecast is available. Past the seven days that forecast covers, Haleakalā's score counts the Moon and darkness only: its usual clouds are mostly the low cloud below the summit. Open-Meteo's data is licensed under CC BY 4.0. Nyx changes it: each night's clouds are averaged over that night's true darkness and eased toward the usual clouds, as described here.") { openMeteoLink;licenseLink }
            block("How sure the forecast is","For the next seven days, Nyx also asks three independent forecast models (NOAA's GFS, ECMWF's IFS and DWD's ICON) for the same hours of true darkness. When their averages are within 15 points of cloud cover they agree; within 35 they roughly agree; beyond that they disagree. Unless they agree, Nyx draws the range of scores they allow. The score itself uses Open-Meteo's best-match forecast. Cloud layers, the coldest hour, dew risk (air within 2 °C of its dew point) and the strongest gust come from the same seven-day forecast. So do rain and snow (named when some hour's chance reaches 25%), thunderstorms and fog (from the forecast's weather codes; fog in particular is hard to forecast, so it reads \"possible\"), and the water vapor above a place: under 10 kg/m², with no haze and a cloudless sky, the air is called very dry, which usually means faint stars stand out well. Visibility is a coarse model value and appears only as a haze hint. Of all these, only the cloud layers can change the score, and only at Haleakalā, where it counts mid and high cloud alone.")
            block("Usual clouds","Beyond the forecast, Nyx knows how cloudy each park's nights usually are in each month: ten years (2015 to 2024) of ERA5, a record of past weather rebuilt from observations, averaged over each night's true darkness at the park's coordinates. At some parks with no viewing spot, the forecast is asked for at a visitor center or another named place in the park, and the usual clouds are for that place too; the Moon, the Sun and true darkness are worked out for the park's center. A month's value stands on its 15th and moves gradually to the next month's, so scores do not jump on the 1st. A night reads it at the nearest new moon, so the nights around one new moon share the same usual clouds and the Moon decides between them. Nights without a forecast are scored with these usual clouds and say so (\"No cloud forecast yet\"), so a park whose winter nights are mostly overcast does not tie a desert and a night nobody can forecast is never treated as clear. They also say how often nights in the month of that new moon are mostly clear (under 30% cloud). It is a long-term average, never a forecast. Contains modified Copernicus Climate Change Service information (2026), from ERA5, 2015 to 2024 (Hersbach et al. 2020; DOI 10.24381/cds.adbb2d47), read from its hourly time series (DOI 10.24381/1cf1ad76; at Denali and Kenai Fjords, its monthly averages by hour of day, DOI 10.24381/cds.f17050d7) and averaged over each night's true darkness by Nyx. Licensed under CC BY 4.0. Neither the European Commission nor ECMWF is responsible for any use that may be made of the Copernicus information or data it contains.") { licenseLink }
            block("Smoke and haze","Aerosol optical depth at 550 nm, from the CAMS global forecast (Copernicus Atmosphere Monitoring Service) through Open-Meteo's air-quality service, covers about five days. It is averaged over the hours of true darkness: below 0.1 is clear air, 0.1 to 0.25 light haze, 0.25 to 0.5 smoke or haze that makes the Milky Way look faint, and 0.5 or more heavy smoke or haze that hides faint stars. From 0.25 a caveat appears beside the score, and smoke caps it: at most 74 from 0.25, at most 59 from 0.5. When no smoke forecast reaches a night, nothing is capped. The same service's dust forecast tells dust from smoke: where at least 50 µg/m³ of dust outweighs all fine particles, the park's air details say dust instead of smoke. Air-quality data: Contains modified Copernicus Atmosphere Monitoring Service information (2026), through Open-Meteo, averaged over the night's true darkness by Nyx. Neither the European Commission nor ECMWF is responsible for any use that may be made of the Copernicus information or data it contains. You can switch this request off in Your privacy.") { openMeteoLink;licenseLink }
            block("Parks and sky glow","The bundled NPS inventory contains \(model.parks.count) national parks. Bortle classes are conservative estimates, not instrument measurements. Dark Sky designations are International Dark Sky Park certifications as of July 2026, cross-checked against the NPS list; a park certified later is not yet marked. Viewing coordinates are approximate, not directions. The sky drawings (Tonight's sky, the Bortle figure and the city comparison) show stars on a moonless night down to the faintest magnitude Bortle's 2001 scale gives each class, about 7.3 at class 2 and 4.5 at class 8; their faintest stars are placed for illustration, not from a catalog. Park data: National Park Service.")
            block("Terrain at the viewing spots","For the U.S. national parks' viewing spots, Nyx knows the real terrain horizon: the ground's height and the highest land in every 5° of compass direction out to 100 km, seen from eye level, with Earth's curvature and normal refraction. It comes from the U.S. Geological Survey's 3D Elevation Program (bare earth, 1 arc-second; at two cliff-edge overlooks, the height of the ground comes from its 1-meter laser survey), checked against Copernicus's WorldDEM, and a spot where the two disagreed is left out. Each spot shows its elevation and how high the land stands; the Milky Way core's line in What's up says when the terrain at the park's main viewing spot hides it, to the nearest ten minutes, and Vision Pro draws that terrain as its skyline. Trees, buildings and anything within 300 m are not included, so a forest edge can stand higher than shown. The score does not use the terrain.")
            block("Binocular sights","What's up names up to three deep-sky objects best placed that night, at least 30° up in true darkness, from a list of 42 naked-eye and binocular objects of both hemispheres: positions and magnitudes from Wikidata, checked against SIMBAD, the Harris globular cluster catalog and the SEDS Messier pages. Faint galaxies and nebulae are offered only under a Bortle 4 sky or darker with the Moon down, and under a Moon more than a quarter lit only objects brighter than magnitude 4 (star clusters 5.5). \"Visible to the eye too\" follows the darkest sky class J. E. Bortle gave each object (class 4 where he named none), with the Moon down.")
            block("The Moon's names","The names of the Moon's seas and craters come from the IAU's Gazetteer of Planetary Nomenclature (USGS), placed on the drawn Moon by the same rotation that draws its map, so each name sits on its feature with the night's tilt and libration. Only features in sunlight are named, more of them on a larger Moon, and a name that would overlap another is left out.")
            block("After dark and busy months","For the U.S. national parks, the After dark panel lists what the National Park Service says about reaching the dark skies at night and through the year: gates and roads closed at night, seasonal road closures that cut off a viewing spot, and reservations that bear on arriving after dark. Each rule was read on its nps.gov page in December 2026, with the sentence it rests on checked against the page, and links to that page. A rule usually in effect in the month of the night shown says so. These are usual patterns, not live road status: closures in force tonight come from the park's alerts. Busy and quiet months are the Park Service's recreation visits, averaged month by month over 2021 to 2025; counting changed at a few parks in those years, so only the pattern is shown.")
            block("Usual night temperatures",paragraphs:[
                "Past the seven days of hourly forecast detail, the night's temperatures are the month's usual ones. They come from ERA5, a record of past weather rebuilt from observations, averaged hour by hour over 2015 to 2024. \"Before dawn\" is the coldest of the two hours before sunrise. It is usually about \(NightClimate.difference(1)) to \(NightClimate.difference(3)) warmer than the average nightly low, so Nyx never calls it the low.",
                "For the U.S. national parks they are adjusted to the elevation of the place the forecast is asked for: the main viewing spot, or another point in the park where no spot is named. Elsewhere they come from a world grid half a degree across, at the average elevation of its cell. A place much higher or lower can be several degrees colder or warmer than said, and a winter night in Alaska several degrees colder. Kenai Fjords and Wrangell-St. Elias, and any place within \(Self.withheldReach), straight-line, of where their forecasts are asked for, show no usual temperatures: weather stations there show ERA5 to be several degrees too warm.",
                "Nyx checked them against NOAA's 1991–2020 normals at 39 stations, 31 of them near parks. Allowing for the gap between before dawn and the nightly low, the typical error is about \(NightClimate.difference(2)), and the largest in any month was about \(NightClimate.difference(7)). A valley floor can be \(NightClimate.difference(2)) to \(NightClimate.difference(4)) colder than said on clear winter nights. Clear nights, the ones worth going out on, are often several degrees colder than the usual night, and the app says so. Dew is mentioned when the air is usually within \(NightClimate.difference(NightClimate.dewSpread)) of its dew point before dawn."])
            block("Measured night skies","For \(MeasuredSky.shared.parks.count) of the \(model.parks.count) parks, the park page also shows what the National Park Service's Night Skies Program measured on the ground: the brightness of the sky overhead, from the Park Service's calibrated all-sky camera, in magnitudes per square arcsecond (higher is darker; the darkest natural skies read about 22), with the observers' Bortle class where they gave one. Each night is the middle value of that night's sets of images. Most sites were measured on one night or a few, between 2001 and 2025 and mostly before 2013, and sky glow has grown since, so these readings are context beside the estimate, not part of the score. A viewing spot shows a reading when a measured site lies within 1 km of it. The data is the Park Service's public night-sky data map, a U.S. Government work in the public domain.")
            block("Night lights from space","Sky glow estimates use NASA Black Marble nighttime lights (VNP46A4, DOI 10.5067/VIIRS/VNP46A4.002; Román et al. 2018), public domain. Nyx adds the 2025 yearly satellite light within 300 km of each park and viewing spot, weakening with distance (Walker's law), and compares the result across the \(SkyGlow.shared.parks.count) parks. The same sum, split by direction, finds the light domes on the horizon; a town is named only when a known one lies near the light. It is a comparison between places, not a measurement of sky brightness: it models no terrain, haze or light color, cannot resolve a lit lodge next to a spot, and cannot tell the darkest skies apart. The satellite misses much of the blue light of white LEDs, so towns that switched to LEDs can look darker than they are. The score keeps the conservative Bortle estimate; the satellite view is context. Growth since 2013 is shown only as a comparison between parks, and not for Alaska, lava, oil-field flaring or almost unlit places, where the change does not come from lighting.")
            block("Away from the parks","For a place that is not one of the U.S. national parks, such as your starting city, a spot you save or a park or dark-sky place in another country, Nyx reads two grids that come with the app. Sky glow comes from the same 2025 NASA night lights, summed within 300 km of every point and checked against 77 published measurements from dark sites to city centers: typically within half a magnitude, closer in dark places. It is shown as an estimate with its Bortle class. Usual clouds come from the same ten years of ERA5, averaged over each month's night on a quarter-degree grid; how often nights are mostly clear is estimated from that average, so it reads \"about\". The U.S. national parks keep their own checked values. Contains modified Copernicus Climate Change Service information (2026), from ERA5, 2015 to 2024.")
            block("The nearest dark sky","When nothing is in reach, or the darkest place in reach has a suburban or brighter sky (Bortle 5 or more), Tonight points to the nearest land that the same sky-brightness grid puts at Bortle 4 or darker and at least two classes darker than what is in reach, within your radius or 500 miles (800 km), whichever is farther. It shows the darkest such stretch a little beyond the first one found, about 5 km inland by Natural Earth's coastline. It has no name and no score, and nobody has checked it for roads, access or safety. Saved as a spot, it gets nights like any other place. Parks that close at night do not count as in reach here.")
            // Credited only when the world catalogue is in this build.
            if Bundle.main.url(forResource:"catalog",withExtension:"json") != nil {
                block("Parks around the world","Beyond the U.S. national parks, the national parks and certified dark-sky places Nyx knows come from Wikidata, a free shared database, under CC0 (no rights reserved). A few certified dark-sky places missing there were added by hand, each checked against its own published source. Each place is one point for what is often a large area, so the sky can differ across it. Its Bortle class and usual clouds are estimates read from the grids described above, not measured there. Nyx has no closure alerts outside the U.S. national parks, so check the park's own site before you go. Forecasts are asked for by whole regions, every place in a 10° square (about 1,100 km from north to south), so a request never shows which place you are looking at.")
            }
            block("Step-free viewing","Step-free notes come from pages on nps.gov, most often the park's own accessibility page, retrieved October 5, 2026. A spot is marked only where an official page says so, and each note shows the sentence it rests on and a link to the page, which opens in Safari. Spots without an official statement show nothing. Night access, gates and seasonal closures are not covered. Conditions change; check with the park.")
            block("Getting there","Access notes for parks a car cannot simply reach, by boat, plane or a limited road, come from each park's Getting there and directions pages on nps.gov, retrieved October 6, 2026. The trip planner leaves out U.S. parks where the night sky takes a boat or plane unless you include them. Schedules and seasons change; check with the park.")
            block("The maps","The land beneath your constellation and on the Parks map is simplified from Natural Earth's 1:50m land and lakes, which are in the public domain. It is decoration, drawn at a scale where small islands disappear. Whether a point lies in the United States, which decides a saved spot's nearest town and which places Tonight weighs, is read from the U.S. Census Bureau's cartographic boundary file of the nation (cb_2023_us_nation_20m), also in the public domain.")
            // Credited only when the starting-places list is in this build.
            if Bundle.main.url(forResource:"places",withExtension:"json") != nil {
                block("Starting points","The towns and cities you can start from come, in the United States, from the U.S. Census Bureau's 2025 Gazetteer Files (Places) and its Vintage 2025 population estimates, which are in the public domain, and everywhere else from GeoNames (geonames.org): every place of 15,000 people or more, under the Creative Commons Attribution 4.0 license (CC BY 4.0). Each place is a single point, not a boundary, and only straight-line distances are measured from it. A spot you save takes its time zone and region from the nearest of these places; near a border, that can be the neighbor's.") { licenseLink }
            }
            block("Access comes first","Nyx is a planning aid, not a guarantee. A score never confirms that a road or park is open. Park updates may be unavailable. Cached alerts and programs show their update time. Check with the park before you go, especially when Nyx has not checked alerts.")
            block("Park-local time","Each park and place has an IANA time zone. A night runs from local noon to the following local noon, and \"tonight\" moves on to the coming evening once the Sun rises. Times shown on detail belong to that park, including changes for daylight saving time. The stars behind each screen are the real sky over that park in the middle of the night's darkness, from the Yale Bright Star Catalogue (Hoffleit and Warren, via NASA HEASARC); they show where the stars are, not whether clouds will hide them. Star names come from the IAU Working Group on Star Names (IAU WGSN); the constellation figures are drawn for Nyx between catalog stars.")
            block("Independent","One independent developer makes Nyx. Nyx is not affiliated with or endorsed by the National Park Service, NASA or DarkSky International, and no organization credited here endorses it.")
        }.padding(NyxMetrics.pagePadding).readableColumn(WideLayout.proseWidth) }
        // `-nyx-scroll 0.5` (DEBUG) opens partway down, for review captures of the lower blocks.
        .defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) })
        .background(NightBackground(veil:0.6)).navigationTitle("About the data").navigationBarTitleDisplayMode(.inline)
    }
    private func block(_ title:LocalizedStringKey,_ content:LocalizedStringKey)->some View { block(title,content) { EmptyView() } }
    private func block<Links:View>(_ title:LocalizedStringKey,_ content:LocalizedStringKey,@ViewBuilder links:()->Links)->some View { block(title,paragraphs:[content],links:links) }
    private func block(_ title:LocalizedStringKey,paragraphs:[LocalizedStringKey])->some View { block(title,paragraphs:paragraphs) { EmptyView() } }
    private func block<Links:View>(_ title:LocalizedStringKey,paragraphs:[LocalizedStringKey],@ViewBuilder links:()->Links)->some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).font(.system(.title2,design:.serif)).accessibilityAddTraits(.isHeader)
            ForEach(paragraphs.indices,id:\.self) { Text(paragraphs[$0]).font(.body).lineSpacing(4).textSelection(.enabled).foregroundStyle(palette.muted) }
            links()
        }
    }
    /// How far around a forecast point ERA5 is withheld (`NightClimate.withheldReach`), in the reader's units.
    private static var withheldReach:String { Measurement(value:NightClimate.withheldReach,unit:UnitLength.meters).formatted(.measurement(width:.abbreviated,usage:.road,numberFormatStyle:.number.precision(.fractionLength(0)))) }
    /// Open-Meteo's licence asks for this exact credit as a link beside its data. Both open in Safari.
    @ViewBuilder private var openMeteoLink:some View { if let url=BrowserLink.openMeteo { sourceLink("Weather data by Open-Meteo.com",url) } }
    @ViewBuilder private var licenseLink:some View { if let url=BrowserLink.creativeCommonsBY { sourceLink("Creative Commons Attribution 4.0 (CC BY 4.0)",url) } }
    private func sourceLink(_ title:LocalizedStringKey,_ url:URL)->some View {
        Link(destination:url) { Label(title,systemImage:"safari").frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle()) }
            .font(.body.weight(.medium)).foregroundStyle(palette.ink).accessibilityHint(Text("Opens in Safari."))
    }
}
/// "About the data" as a row with a mark and a chevron, the same at the foot of Learn and of a park.
struct AboutDataLink:View {
    @Environment(\.nyx) private var palette
    var body:some View {
        NavigationLink { AboutDataView() } label:{
            HStack { Label("About the data",systemImage:"info.circle");Spacer();Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted).accessibilityHidden(true) }
                .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
        }.foregroundStyle(palette.ink)
    }
}
#Preview("About the data") { NavigationStack { AboutDataView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("About the data • AX5") { NavigationStack { AboutDataView() }.environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Privacy AX5") { NavigationStack { PrivacyView() }.environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
/// Your privacy → Advanced: how many forecast requests this iPhone sent today, and what Open-Meteo
/// counts them as (`CallLedger`, kept on this iPhone and never sent). Quiet and closed by default.
struct ForecastRequestsToday: View {
    @Environment(\.nyx) private var palette
    /// `-nyx-advanced` (DEBUG), or the Advanced route (`-nyx-screen nps-key`), opens it for screenshots and audits.
    @State private var expanded=DebugScenario.isEnabled("advanced") || DebugScenario.screen == "nps-key"
    var body: some View {
        DisclosureGroup(isExpanded:$expanded) {
            // Read when shown: the ledger is a small file's worth of entries.
            let today=CallLedger.shared.today()
            VStack(alignment:.leading,spacing:10) {
                LabeledContent("Requests today") { Text(today.requests,format:.number).monospacedDigit() }
                LabeledContent("Calls, as Open-Meteo counts them") { Text(Int(today.calls.rounded()),format:.number).monospacedDigit() }
                Text("Counted on this iPhone since midnight and never sent anywhere. Open-Meteo counts each place in a request as one call. Its free service allows 10,000 calls a day from each network address, shared by every device on that network, so Nyx paces its requests and waits whenever the service asks.")
                    .font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            }.padding(.top,6)
        } label:{ Text("Forecast requests on this iPhone").font(.subheadline).frame(maxWidth:.infinity,minHeight:44,alignment:.leading) }
        .tint(palette.ink)
    }
}
/// Your privacy → Advanced: an NPS key of the person's own, used instead of the key every install
/// shares. Free from nps.gov; kept in the Keychain on this device; never shown again in full.
struct NPSKeyField: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(PlanModel.self) private var model
    /// `-nyx-advanced` (DEBUG), or its own route (`-nyx-screen nps-key`), opens it for screenshots and audits.
    @State private var expanded=DebugScenario.isEnabled("advanced") || DebugScenario.screen == "nps-key"
    @State private var draft=""
    /// `-nyx-nps-key-refused` (DEBUG): a saved key the Park Service refused, for screenshots.
    @State private var saved=NPSKeyStore().key != nil || DebugScenario.isEnabled("nps-key-refused")
    @State private var message:String?
    /// Where VoiceOver goes once the control it was on is gone: the field after a key is removed,
    /// the line saying the key is in use after one is saved.
    @AccessibilityFocusState private var focus:KeyFocus?
    private enum KeyFocus: Hashable { case field, inUse }
    var body: some View {
        DisclosureGroup(isExpanded:$expanded) {
            VStack(alignment:.leading,spacing:10) {
                Text("Park alerts use a key every copy of Nyx shares, limited to 1,000 requests an hour. If alerts are often busy, you can use a free key of your own from the National Park Service. It stays in this device's Keychain and is sent only to developer.nps.gov.")
                    .font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                if saved {
                    Label("Using your own key.",systemImage:"key").font(.subheadline).accessibilityFocused($focus,equals:.inUse)
                    if model.npsKeyRefused || DebugScenario.isEnabled("nps-key-refused") {
                        Label("The Park Service did not accept this key. Remove it to use the shared key again.",systemImage:"exclamationmark.triangle").labelStyle(.caution).font(.caption).fixedSize(horizontal:false,vertical:true)
                    }
                    Button("Remove my key",role:.destructive) {
                        NPSKeyStore().remove(); saved=false; message=nil
                        // The button goes with the key: focus moves to the field that takes its place, and it is said.
                        moveFocus(to:.field,saying:String(localized:"Using the shared key again."))
                        Task { await model.npsKeyChanged() }
                    }.frame(minHeight:44)
                } else {
                    // Monospaced once typed, so a key's characters can be told apart; the prompt in the body face, so it fits whole.
                    // A secure field cannot wrap: at accessibility sizes the prompt is the short "Your key" (the
                    // heading above names it), and VoiceOver still hears the field's whole name.
                    SecureField("Your National Park Service key",text:$draft,prompt:typeSize.isAccessibilitySize ? Text("Your key") : nil).textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never).font(draft.isEmpty ? .body : .body.monospaced())
                        .submitLabel(.done).onSubmit(save).accessibilityFocused($focus,equals:.field)
                    Button("Use this key",action:save).disabled(draft.isEmpty).frame(minHeight:44)
                }
                if let message { Label(message,systemImage:"exclamationmark.triangle").labelStyle(.caution).font(.caption).fixedSize(horizontal:false,vertical:true) }
            }.padding(.top,6)
        } label:{ Text("Use your own National Park Service key").font(.subheadline).frame(maxWidth:.infinity,minHeight:44,alignment:.leading) }
        .tint(palette.ink)
        // The refusal arrives later, with the request the new key made: heard as well as seen.
        .onChange(of:model.npsKeyRefused) { _,refused in
            if refused { Self.announce(String(localized:"The Park Service did not accept this key. Remove it to use the shared key again.")) }
        }
    }
    private func save() {
        guard NPSKeyStore.plausible(draft) else { say(String(localized:"That does not look like a National Park Service key. Keys are about 40 letters and numbers.")); return }
        if NPSKeyStore().save(draft) {
            draft=""; saved=true; message=nil
            moveFocus(to:.inUse,saying:String(localized:"Using your own key."))
            Task { await model.npsKeyChanged() }
        } else { say(String(localized:"The key could not be saved. Try again.")) }
    }
    /// Shows the caution under the field and says it to VoiceOver, which would not otherwise hear it.
    private func say(_ text:String) {
        message=text
        Self.announce(text)
    }
    private static func announce(_ text:String) { AccessibilityNotification.Announcement(text).post() }
    /// Once the new control is on screen (a moment after the update that adds it), VoiceOver focus
    /// moves to it, then the change is said ahead of its label, so the line is not cut off by the move.
    private func moveFocus(to target:KeyFocus,saying text:String) {
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(150))
            focus=target
            NightListener.announce(text,priority:.high)
        }
    }
}
