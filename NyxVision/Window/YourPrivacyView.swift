import SwiftUI

/// Your privacy on Vision Pro: what leaves the headset, the iPhone's four optional services in its
/// order (cloud forecasts with Haleakalā's summit cloud layers, smoke and haze, the aurora forecast,
/// park alerts), each with its switch, and that nothing else does. Each switch is the preference the transport checks before
/// any connection (`SafeHTTP`), so off means no request at all.
struct YourPrivacyView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.visionPalette) private var palette
    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        Text("Nyx has no account, no ads, no tracking.").font(.system(.title3, design: .serif))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Only the four optional updates below go out to the internet from this Apple Vision Pro, each with its own switch. Your location is never requested here, and nothing is measured or shared.")
                            .fixedSize(horizontal: false, vertical: true)
                        // The one other thing that leaves: Handoff (`VisionHandoff`), to the person's own devices.
                        Text("Handoff offers the park and night on screen to your own devices signed in to the same Apple Account, so you can continue there.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(palette.rowFill)
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("What is sent").font(.subheadline.weight(.semibold))
                            Text("The public coordinates and park codes of the \(model.parks.count) national parks. Nothing about you.")
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                        Toggle("Cloud forecasts", isOn: $model.forecastsOn)
                            .accessibilityHint(Text("Shows each night's forecast clouds in the score and the sky"))
                        Text("Clouds only, from api.open-meteo.com: the forecast for all the parks at most every six hours while Nyx is open, and the cloud layers above Haleakalā's summit at most every twelve hours. The service receives network information such as your IP address.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Text(status).font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Toggle("Smoke and haze", isOn: $model.smokeOn)
                            .accessibilityHint(Text("Counts forecast smoke and haze in every score"))
                        Text("Requests go to air-quality-api.open-meteo.com, the same provider's air-quality service, for all \(model.parks.count) parks together, up to 50 in each request, using only the same public coordinates as the cloud forecasts. It returns the CAMS aerosol forecast that warns when smoke or haze will hide faint stars. The service receives network information such as your IP address.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Text(smokeStatus).font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Toggle("Aurora forecast", isOn: $model.auroraOn)
                            .accessibilityHint(Text("Shows when aurora may reach a park, in What's up"))
                        Text("Nyx asks services.swpc.noaa.gov, the U.S. Space Weather Prediction Center at NOAA, for its forecast of geomagnetic activity (the Kp index) for the next three days: one file for the whole world, at most every three hours. The request names no place and nothing about you. The service receives network information such as your IP address.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Text(auroraStatus).font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                            .id("aurora")
                        Toggle("Park alerts", isOn: $model.alertsOn)
                            .accessibilityHint(Text("Shows park closures and safety alerts beside every score"))
                        Text("Alerts for all \(model.parks.count) U.S. national parks arrive in one request to developer.nps.gov, at most every six hours, so it never reveals which parks interest you. Your coordinates are never sent. The service receives network information such as your IP address.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        Text(alertsStatus).font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        // Every pace above is counted from the last request that worked; a failed one is asked
                        // again at the next half-hour refresh, or an hour later (`ParkStore.retryable`, `AuroraService`).
                        Text("Each pace above follows a request that worked. After one that fails, Nyx may ask again sooner, at the next refresh or an hour later.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                            .id("paces")
                    } header: {
                        VisionEyebrow(text: "Optional data updates")
                    }
                    .listRowBackground(palette.rowFill)
                    Section {
                        Text("Turning forecasts off stops new requests. The last forecast stays on this device and counts less as it ages, then the park's usual clouds take over. Turning smoke and haze off removes the smoke forecast, and scores say smoke is not counted. Turning park alerts off stops new requests; closures already here stay beside the score. Turning the aurora forecast off removes it from this device. The Moon, the stars and every score still work offline.")
                            .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(palette.rowFill)
                }
                // Switches that are on in the iPhone's violet, not the system's green.
                .tint(palette.controlTint)
                // DEBUG captures (`-nyx-vision-privacy-bottom`): the aurora forecast's status line in view;
                // `-nyx-vision-privacy-end`: the section's last line.
                .task {
                    let end = VisionDebug.isEnabled("vision-privacy-end")
                    guard end || VisionDebug.isEnabled("vision-privacy-bottom") else { return }
                    try? await Task.sleep(for: .seconds(2))
                    proxy.scrollTo(end ? "paces" : "aurora", anchor: .center)
                }
            }
            .navigationTitle(Text("Your privacy"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.quietAtNight(palette) }
            }
        }
        .frame(minWidth: 560, minHeight: 600)
        // A sheet is its own presentation: it takes night vision's red here, as the window does.
        .modifier(NightVisionFilter(enabled: palette.nightVision, red: palette.base.red))
        .background {
            // The window's night behind the sheet too: the glass alone left muted words at about 3:1 in a bright room.
            if palette.nightVision { palette.nightPanel } else { palette.nightWash.ignoresSafeArea().accessibilityHidden(true) }
        }
    }
    /// When the last forecast arrived, in this headset's time. Each of these lines ends in a time and
    /// is closed here, not in the catalog: "2:00 p.m." takes no second period.
    private var status: String {
        guard let last = model.lastForecast else { return String(localized: "No forecast on this device yet.") }
        return Sentences.end(String(localized: "Last forecast: \(last.formatted(date: .abbreviated, time: .shortened))"))
    }
    private var smokeStatus: String {
        guard let last = model.lastSmoke else { return String(localized: "No smoke forecast on this device yet.") }
        return Sentences.end(String(localized: "Last smoke forecast: \(last.formatted(date: .abbreviated, time: .shortened))"))
    }
    /// When this headset last received NOAA's aurora forecast.
    private var auroraStatus: String {
        guard let last = model.aurora?.updated else { return String(localized: "No aurora forecast on this device yet.") }
        return Sentences.end(String(localized: "Last aurora forecast: \(last.formatted(date: .abbreviated, time: .shortened))"))
    }
    /// When the last park update arrived; without a key built in, that none is asked for. A key the
    /// Park Service did not accept is said after it, in the words beside the scores.
    private var alertsStatus: String {
        let refused = model.alertsRefusal.map { MissingInput.refusal($0, cached: model.alerts != nil) } ?? ""
        if let last = model.alerts?.updated { return Sentences.join([Sentences.end(String(localized: "Last park update: \(last.formatted(date: .abbreviated, time: .shortened))")), refused]) }
        return ParkStore.usable(VisionModel.npsKey) ? Sentences.join([String(localized: "No park update on this device yet."), refused])
            : String(localized: "This copy of Nyx has no National Park Service key, so park alerts are not requested.")
    }
}

#Preview("Your privacy") {
    YourPrivacyView().environment(VisionModel(now: .now))
}

#Preview("Your privacy, accessibility size") {
    YourPrivacyView().environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility3)
}

#Preview("Your privacy, largest accessibility size") {
    YourPrivacyView().environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility5)
}

#Preview("Your privacy, night vision") {
    YourPrivacyView().environment(VisionModel(now: .now)).environment(\.visionPalette, VisionPalette(nightVision: true))
}
