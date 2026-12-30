import SwiftUI

/// One park's night: the score and the Moon, the night's hours, the darkest nights ahead, what's
/// up, and the sky at the moment on the ornament's clock, as text. That last list is the way to stand under the same sky
/// without the immersive space, and what VoiceOver reads.
struct NightDetail: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var numeral = 108
    @ScaledMetric(relativeTo: .largeTitle) private var moonSide = 190
    /// The Moon's named seas and craters over the disc, as on the iPhone (`MoonLabels`).
    @AppStorage("moonNames") private var names = false
    /// How far above the night's resting place its words fade out, short of the window's title.
    private static let fade: CGFloat = 24
    var body: some View {
        // Only the plan here: the clock's moment changes every frame of a sweep, and only the
        // written sky below (`SkyNow`) reads it, so nothing else in the window re-evaluates.
        if let plan = model.plan {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 34) {
                        header(plan)
                        facts(plan)
                        // The darkest nights from tonight on: a tap brings one here.
                        DarkestAhead(park: plan.park).id("ahead")
                        // The sky, then where to stand under it: what's up and the sky at the clock's moment
                        // read as one, before the park's viewing spots.
                        whatsUp(plan)
                        SkyNow(plan: plan).id("now")
                        ViewingSpots(park: plan.park).id("spots")
                        honesty(plan)
                    }
                    .padding(.horizontal, 48).padding(.top, 8).padding(.bottom, 120)
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .id("night")
                }
                // Gone before it reaches the title, rather than blurred behind it (the system's own edge effect
                // cannot be set on visionOS). The fade lies above the night's resting place, so nothing at the top dims.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
                        Color.black
                    }
                    .padding(.top, -Self.fade).padding(.horizontal, -200).padding(.bottom, -400)
                }
                // Another park starts at its score and how to get in; another night of the same park keeps the place.
                .onChange(of: plan.park.id) { proxy.scrollTo("night", anchor: .top) }
                // DEBUG captures: `-nyx-vision-ahead`, the darkest nights ahead in view at the window's foot;
                // `-nyx-vision-scroll spots` (or `now`), that part of the night at the window's top.
                .task(id: plan.park.id) {
                    let target = VisionDebug.isEnabled("vision-ahead") ? "ahead" : VisionDebug.scroll
                    guard let target else { return }
                    try? await Task.sleep(for: .seconds(2))
                    proxy.scrollTo(target, anchor: target == "ahead" ? .bottom : .top)
                }
            }
            .navigationTitle(Text(plan.park.shortName))
            .background {
                palette.nightWash.ignoresSafeArea().accessibilityHidden(true)
            }
        } else if model.parks.isEmpty {
            ParkDataUnavailable()
        } else {
            // The iPhone's constellation loader: a figure traced star by star, its words read to
            // VoiceOver as progress, standing still beside the system spinner under Reduce Motion.
            ConstellationTrace(ink: palette.ink, accent: palette.accent, reduceMotion: reduceMotion)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func header(_ plan: NightPlan) -> some View {
        let park = plan.park
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 44) { scoreBlock(plan); Spacer(minLength: 0); moon(plan) }
            // Stacked (narrow window, large text): the score, its band and any closure first, so they
            // never fall below the fold under the Moon, and VoiceOver reads them first, as side by side.
            VStack(alignment: .leading, spacing: 24) { scoreBlock(plan); moon(plan) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("\(park.name), night of \(park.nightDateLabel(plan.sky.evening))"))
    }
    private func scoreBlock(_ plan: NightPlan) -> some View {
        let inputs = model.inputs, park = plan.park
        return VStack(alignment: .leading, spacing: 10) {
            // The iPhone's eyebrow (states and Dark Sky status: data, not a slogan), and the night's date under it.
            VStack(alignment: .leading, spacing: 4) {
                VisionEyebrow(verbatim: park.parkEyebrow, meta: true)
                Text(park.dayLabel(plan.sky.evening)).font(.subheadline).foregroundStyle(palette.muted)
            }
            Text(plan.score.value, format: .number)
                .scoreNumeral(size: numeral, accent: palette.accent)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(plan.score.value)))
                .accessibilityLabel(Text("Darkness score"))
                .accessibilityValue(Text(plan.night.scoreWithBasis))
            // The band alone: the caption below always opens with the basis ("Early look: …"). Heard
            // once, in the score's value above ("94 out of 100, Pristine"), so hidden from VoiceOver here.
            Text(plan.score.band.label).bandWord(.title, ink: palette.ink).accessibilityHidden(true)
            // The scale, as under the iPhone's dial; left out at accessibility sizes, where it grew
            // larger than the band (the score's spoken value says "out of 100").
            if !typeSize.isAccessibilitySize {
                Text("Darkness / 100").font(.caption2).foregroundStyle(palette.muted).accessibilityHidden(true)
            }
            // Getting in is what must never be lost: directly under the score, every line in the one order
            // every device has (`AccessLine`): that the park closes at night, its closure, else its danger
            // alert. Closures not checked are said last, in `accessNote` below.
            ForEach(AccessLine.lines(park, closure: inputs.closure(park), danger: inputs.danger(park)), id: \.self) { line in
                VisionCaution(line: line).font(.headline)
            }
            // Smoke or haze thick enough to wash out the Milky Way, in ink beside the score, by
            // the iPhone's rule and words (`Night.smokeCaveat`), whether or not it holds the score down.
            if let smoke = plan.night.smokeCaveat {
                Label(smoke, systemImage: "smoke").font(.callout).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
            }
            // The weakest link, when it holds the score below its parts ("Clouds limit tonight to 55.").
            if let limit = plan.score.limitSentence(tonight: model.isTonight(plan)) {
                Text(limit).font(.callout).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
            }
            // What the clouds rest on, in the iPhone's words.
            Text(model.cloudCaption(plan.night))
                .font(.callout).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            // What the score could not count (smoke switched off or not here yet), and where the
            // park's access stands when no closure does (or that an old update cannot be renewed), in the iPhone's words.
            ForEach([inputs.smokeNote(park, night: plan.night), inputs.accessNote(park)].compactMap { $0 }, id: \.self) { note in
                Text(note).font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            GettingThere(park: park)
        }
        // A column beside the Moon; at accessibility sizes the Moon stands below, and the words take the full width.
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 380, alignment: .leading)
        // Another night or park is there at once, words and numeral with its Moon: each fading on its own, one
        // night's date and score could stand beside another's Moon while the list was being sorted.
        .animation(nil, value: "\(park.id) \(plan.night.id.timeIntervalSince1970)")
        // The same night's new score (a forecast arriving) rolls in on the shared spring; under Reduce Motion it cross-fades.
        .animation(NyxMotion.spring(reduced: reduceMotion), value: plan.score.value)
    }
    private func moon(_ plan: NightPlan) -> some View {
        // One figure for the eye and VoiceOver: the night's, as the list, the Moon volume and the
        // iPhone give it. The picture is the Moon at its highest that night, and says so.
        return VStack(spacing: 10) {
            VisionMoon(geometry: plan.moon,
                       label: Sentences.join([Sentences.end(plan.sky.moon.spoken),
                                              Sentences.end(String(localized: "Drawn as seen at \(plan.park.time(plan.moonMoment))")),
                                              names ? MoonFeatures.shared.spoken(geometry: plan.moon, side: moonSide) ?? "" : ""]))
                .frame(width: moonSide, height: moonSide)
                .overlay { if names { MoonLabels(geometry: plan.moon, side: moonSide, ink: palette.ink).transition(.opacity) } }
                .background {
                    // A piece of night behind the Moon, so even a new moon reads as a disc against the sky.
                    Circle().fill(RadialGradient(colors: [NyxPalette.nebula.opacity(palette.nightVision ? 0.3 : 0.75), NyxPalette.indigo.opacity(0.5), .clear],
                                                 center: .center, startRadius: moonSide*0.3, endRadius: moonSide*0.85))
                        .frame(width: moonSide*1.7, height: moonSide*1.7)
                        .accessibilityHidden(true)
                }
                .shadow(color: palette.ink.opacity(0.12*plan.moon.illumination), radius: 30)
            // For the eye: VoiceOver hears both in the Moon's own label above, as on the iPhone (`MoonHero`).
            Group {
                Text(plan.sky.moon.name).font(.system(.headline, design: .serif))
                Text(plan.sky.moon.litText).font(.subheadline).foregroundStyle(palette.muted)
            }
            .accessibilityHidden(true)
            if !MoonFeatures.shared.features.isEmpty {
                Button { withAnimation(NyxMotion.spring(reduced: reduceMotion)) { names.toggle() } } label: { Label(names ? "Hide names" : "Show names", systemImage: names ? "tag.slash" : "tag") }
                    .quietAtNight(palette)
                    .accessibilityHint(Text("Shows or hides the names of the Moon's seas and craters in sunlight."))
            }
        }
    }

    private func facts(_ plan: NightPlan) -> some View {
        let park = plan.park, sky = plan.sky
        let darkness: String = if let start = sky.darkStart, let end = sky.darkEnd, end > start {
            String(localized: "\(park.time(start)) – \(park.time(end))")
        } else { SkyConditions.noDarknessMessage(tonight: model.isTonight(plan)) }
        // The reader's own units ("6 hr, 40 min", "6 Std., 40 Min."), as the iPhone writes a span.
        let hours = sky.darkHours > 0 ? Duration.seconds(sky.darkHours*3600).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) : nil
        // The rise and set before sunrise in time order, or that the Moon stays up or down, as on iPhone.
        // In a card this narrow the line breaks only between the two, never "Sets" from its time.
        let moonLine = sky.moonTimes(park: park).components(separatedBy: " · ").map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
        // Three columns side by side; stacked at accessibility sizes, where columns would clip.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        // Without true darkness the score counts the Moon by its phase alone (`ScoreEngine.score`): said in
        // the iPhone breakdown's words. Otherwise at a glance, as the iPhone's Moonlight caption says it
        // (`SkyConditions.moonShort`): the rise and set are the value above, so the note says what they mean
        // for true darkness ("Dark until 7:48 PM"). Under "Sets 7:39 PM", "Moon-free from 7:39 PM", as
        // "Moon-free until" goes under a rise.
        let moonNote: String = if sky.darkHours <= 0 { String(localized: "With no true darkness, the Moon counts by how much of it is lit.") }
            else if case .setsAt(let set) = sky.moonInDarkness { String(localized: "Moon-free from \(park.time(set))") }
            else { sky.moonShort(park: park) }
        // The month's usual night (ERA5), in the iPhone's words: there is no hourly forecast detail here.
        let month = park.calendar.component(.month, from: plan.sky.evening)
        let usual = NightClimate.shared.lines(park, month: month)
        return VStack(alignment: .leading, spacing: 12) {
            // Fixed to its own tallest card, so every card in the row takes that height: in a scroll view a
            // row is offered no height, and `maxHeight: .infinity` alone left each card its own.
            layout { factCells(darkness, hours, moonLine, moonNote, park, dipper: LittleDipper.reading(plan.night)) }
                .fixedSize(horizontal: false, vertical: true)
            if let usual {
                Text(Sentences.join([usual.temperatures, usual.dew ?? ""])).font(.callout).foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder private func factCells(_ darkness: String, _ hours: String?, _ moonLine: String, _ moonNote: String, _ park: Park, dipper: LittleDipper.Reading?) -> some View {
        Fact(title: "True darkness", value: darkness, note: hours.map { "\($0) · \(park.timeZoneName)" } ?? park.timeZoneName)
        Fact(title: "Moon", value: moonLine, note: moonNote)
        // The iPhone's words: the class on its scale (its sky glow page), and the note that calls it an
        // estimate (`ScoreBreakdownView`). The designation is the eyebrow's.
        // The Little Dipper count, as the iPhone's breakdown says it under Sky glow: the same reading of the
        // same Moon, clouds and air the score counted. On its own, as there: run on after the sky glow's note,
        // its "not part of the score" read as the sky glow's, which does count.
        Fact(title: "Sky glow", value: park.bortleValue, note: Park.bortleNote, aside: dipper?.sentence)
    }

    private func whatsUp(_ plan: NightPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VisionEyebrow(text: model.isTonight(plan) ? "What's up tonight" : "What's up this night")
            // The iPhone's and the watch's order (`WhatsUp.layout`): rows, then a line each for the quieter things.
            let layout = plan.whatsUp.layout
            ForEach(layout.first + plan.whatsUp.planets + layout.after) { item in
                VStack(alignment: .leading, spacing: 4) {
                    WordsRow(spacing: 10) {
                        Text(item.title).font(.system(.title3, design: .serif))
                        if let note = item.note { Text(note).font(.subheadline).foregroundStyle(palette.muted) }
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        // A planet's sentence below gives its times: no figure beside the name, as on the iPhone.
                        if item.kind != .planet, let value = item.value { Text(value).font(.headline).monospacedDigit().foregroundStyle(palette.ink) }
                    }
                    Text(item.detail).font(.body).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                    if let gloss = plan.whatsUp.gloss(item) { Text(gloss).font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true) }
                    if let footnote = item.footnote { Text(footnote).font(.footnote).foregroundStyle(palette.muted) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(plan.whatsUp.spoken(item)))
            }
            ForEach(layout.mentions) { item in
                Text(verbatim: WhatsUp.mentionLine(item, gloss: plan.whatsUp.gloss(item)))
                    .font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(plan.whatsUp.spoken(item)))
            }
        }
    }

    private func honesty(_ plan: NightPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(VisionModel.honesty(plan))
            Text("Times are park-local. Moonrise and moonset agree with the U.S. Naval Observatory to within about a minute, except where the Moon only skims the horizon in the far north; terrain can shift what you see. Planets are good to about a degree. In the sky, the Moon is drawn larger than life so its phase reads; its place is true.")
        }
        .font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// Where to stand: the park's viewing spots named for the night sky on nps.gov (`parks.json`), as
/// the iPhone's park page lists them ("Places to settle in"), each with its own note (a spot outside
/// the park, one on another time zone) and the shared caveat once at the foot. The headset gives no
/// coordinates or directions: the iPhone carries those to the park.
private struct ViewingSpots: View {
    @Environment(\.visionPalette) private var palette
    let park: Park
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VisionEyebrow(text: "Places to settle in")
            if park.viewingSpots.isEmpty {
                Text(park.noViewingSpot)
                    .foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(park.viewingSpots, id: \.name) { spot in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(spot.name).font(.system(.title3, design: .serif)).fixedSize(horizontal: false, vertical: true)
                        if let lead = spot.lead {
                            Text(lead).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("From nps.gov. Check current access, hours and closures with the park.")
                    .font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The sky at the clock's moment, written out: the one part of the night that reads the clock, so
/// a sweep re-evaluates this list and nothing else.
private struct SkyNow: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.visionPalette) private var palette
    let plan: NightPlan
    var body: some View {
        if let moment = model.skyMoment { skyNow(plan, moment) }
    }
    private func skyNow(_ plan: NightPlan, _ moment: SkyMoment) -> some View {
        let park = plan.park
        // The core by the immersive sky's own rule (`SkyDome.coreLook`), as it labels the core and VoiceOver hears it there.
        let bodies = ([moment.moon] + moment.visiblePlanets + (moment.coreShown ? [moment.core] : []) + [moment.shownRadiant].compactMap { $0 }).filter(\.up)
        return VStack(alignment: .leading, spacing: 18) {
            VisionEyebrow(text: "The sky at \(park.time(moment.date))")
            Text(moment.twilight).font(.system(.title3, design: .serif))
            // In a bright sky there are no stars or planets to speak for: the line above says why.
            if bodies.isEmpty && moment.sunAltitude <= -6 {
                Text("No Moon or planets above the horizon. The stars have the sky to themselves.").foregroundStyle(palette.muted)
            }
            ForEach(bodies) { body in
                WordsRow(spacing: 12) {
                    Text(body.name).font(.body.weight(.medium))
                    Text(body.place).foregroundStyle(palette.muted)
                    // The night's figure, as the Moon above gives it, so the window reads one percentage.
                    if body.kind == .moon { Text(plan.sky.moon.litText).foregroundStyle(palette.muted) }
                    if body.kind == .planet { Text(WhatsUp.brightness(body.magnitude)).foregroundStyle(palette.muted) }
                }
                .accessibilityElement(children: .combine)
            }
            clouds(plan, moment)
        }
    }
    /// "Forecast clouds": the hour's cover the sky draws, or why none is drawn, in the words the
    /// immersive sky speaks, as a value with no full stop like the others here (`NightPlan.cloudValue`).
    private func clouds(_ plan: NightPlan, _ moment: SkyMoment) -> some View {
        let cloud = plan.cloud(at: moment.date), value = plan.cloudValue(at: moment.date)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: cloud == nil ? "cloud" : "cloud.fill").foregroundStyle(palette.muted).accessibilityHidden(true)
            WordsRow(spacing: 12) {
                Text("Forecast clouds").font(.body.weight(.medium))
                Text(value).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A name and what is said of it, on one line; stacked at accessibility sizes, where a line would squeeze each
/// into a narrow column.
private struct WordsRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let spacing: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
        layout { content }
    }
}

/// How a visitor reaches the park's night sky, where a car cannot simply drive to it (`Park.accessNote`):
/// the iPhone's `AccessNoteLabel`, its glyph pinned to the first line. Nothing for the parks you can drive into.
/// Under the score, and on the next meteor shower's row in the park list.
struct GettingThere: View {
    @Environment(\.visionPalette) private var palette
    let park: Park
    var font: Font = .footnote
    var body: some View {
        if let note = park.accessNote {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: park.drivable ? "car.fill" : "ferry").accessibilityHidden(true)
                Text(note).fixedSize(horizontal: false, vertical: true)
            }
            .font(font).foregroundStyle(palette.muted)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Getting there: \(note)"))
        }
    }
}

private struct Fact: View {
    @Environment(\.visionPalette) private var palette
    let title: LocalizedStringKey
    let value: String
    let note: String
    /// A second reading that stands beside the fact, not part of it: under a hairline, and heard on its own.
    var aside: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                // A fact's name over its value, quieter than a section's heading (the iPhone's breakdown rows).
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(palette.muted).accessibilityAddTraits(.isHeader)
                Text(value).font(.system(.title3, design: .serif)).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                Text(note).font(.footnote).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let aside {
                Rectangle().fill(palette.line).frame(height: palette.hairline).accessibilityHidden(true)
                Text(aside).font(.footnote).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
        .background(palette.cardFill, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(palette.line, lineWidth: palette.hairline))
    }
}

/// When the bundled park list cannot be read: say so plainly instead of an endless spinner.
struct ParkDataUnavailable: View {
    @Environment(\.visionPalette) private var palette
    var body: some View {
        ContentUnavailableView {
            Label("Park data unavailable", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Nyx could not read the park list that ships inside the app. Reinstalling Nyx restores it.")
        }
        // As the empty search: the system's greys are too dim through night vision's red.
        .foregroundStyle(palette.ink, palette.muted, palette.muted)
    }
}

#Preview("Night detail") {
    NavigationStack { NightDetail() }.environment(VisionModel(now: .now))
}

#Preview("Night detail, Denali in June") {
    // No true darkness: the moon line comes from its height, and the note says why there is no share.
    let model = VisionModel(now: (try? Date("2026-06-21T21:00:00Z", strategy: .iso8601)) ?? .now)
    model.selectedID = "dena"
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, a partial lunar eclipse, its word explained") {
    let model = VisionModel(now: (try? Date("2026-08-27T21:00:00Z", strategy: .iso8601)) ?? .now)
    model.selectedID = "jotr"
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, a spot outside the park: Great Basin") {
    let model = VisionModel(now: .now)
    model.selectedID = "grba"
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, a park that closes at night: White Sands") {
    let model = VisionModel(now: .now)
    model.selectedID = "whsa"
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, a park that closes at night, largest accessibility size") {
    let model = VisionModel(now: .now)
    model.selectedID = "whsa"
    return NavigationStack { NightDetail() }.environment(model).dynamicTypeSize(.accessibility5)
}

#Preview("Night detail, by boat or plane: Dry Tortugas") {
    let model = VisionModel(now: .now)
    model.selectedID = "drto"
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, by boat or plane, largest accessibility size") {
    let model = VisionModel(now: .now)
    model.selectedID = "drto"
    return NavigationStack { NightDetail() }.environment(model).dynamicTypeSize(.accessibility5)
}

#Preview("Night detail, no viewing spot named") {
    let model = VisionModel(now: .now)
    model.selectedID = model.parks.first { $0.viewingSpots.isEmpty }?.id
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, accessibility size") {
    NavigationStack { NightDetail() }.environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility3)
}

#Preview("Night detail, largest accessibility size") {
    NavigationStack { NightDetail() }.environment(VisionModel(now: .now)).dynamicTypeSize(.accessibility5)
}

#Preview("Night detail, night vision and Reduce Transparency") {
    let model = VisionModel(now: .now)
    model.nightVision = true
    return NavigationStack { NightDetail() }.environment(model).environment(\.visionPalette, VisionPalette(nightVision: true, solid: true))
}

#if DEBUG
#Preview("Night detail, forecast 60% cloud") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 60, issued: .now)
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, past the forecast") {
    // Twenty nights ahead: "No cloud forecast yet." in the caption, the written sky and the plaque.
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 40, issued: .now)
    model.nightOffset = 20
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Night detail, early look") {
    let model = VisionModel(now: .now)
    model.forecasts = VisionModel.fixture(parks: model.parks, cover: 40, issued: .now)
    model.nightOffset = 6
    return NavigationStack { NightDetail() }.environment(model)
}

#Preview("Loading, and loading under Reduce Motion") {
    let palette = VisionPalette()
    return HStack {
        ConstellationTrace(ink: palette.ink, accent: palette.accent, reduceMotion: false)
        ConstellationTrace(ink: palette.ink, accent: palette.accent, reduceMotion: true)
    }
    .glassBackgroundEffect()
}

#Preview("Park data unavailable") {
    NavigationStack { NightDetail() }.environment(VisionModel(now: .now, parks: []))
}
#endif
