import CoreHaptics
import Foundation
import Testing
import SwiftUI
import SwiftData
import Accessibility
@testable import Nyx

/// Accessibility: a red for every eye, a field screen bright enough to read, the river
/// without a drag, shorter park rows, the Moon by name, the night in the hand, a tone toward the
/// sky, journal photo descriptions, the Assistive Access card and the sky map's order.
@MainActor @Suite struct AccessibilityTests {
    let engine=AstronomyEngine()
    func night(_ park:Park,_ day:String,score:Int=80,forecast:Bool=true) throws -> Night {
        let sky=engine.conditions(for:park,on:park.evening(try date(day+"T20:00:00Z")))
        return Night(park:park,sky:sky,score:ScoreEngine().score(sky:sky,bortle:park.bortleEstimate,cloudCover:forecast ? 5 : nil),cloudCover:forecast ? 5 : nil,forecastUpdated:forecast ? .now : nil)
    }

    // MARK: Red for every eye

    /// The brighter red keeps primary and secondary text above 4.5:1 on black and on the night
    /// panel for typical, protan and deutan eyes (Machado 2009), as the standard red now does too.
    @Test func brighterRedPassesForColourBlindEyes() {
        let black=SIMD3<Double>(0,0,0)
        let grey=0.2126*0.07+0.7152*0.008+0.0722*0.005
        for vision in ColorVision.allCases {
            let red=NightTint.brighter.rgb, panel=red*grey
            #expect(vision.contrast(red,black)>=4.5, "primary on black, \(vision)")
            #expect(vision.contrast(red*0.96,black)>=4.5, "secondary on black, \(vision)")
            #expect(vision.contrast(red,panel)>=4.5, "primary on the panel, \(vision)")
        }
        // The standard red, the default on every surface, passes for protans too; the brighter one is extra room.
        #expect(ColorVision.protan.contrast(NightTint.standard.rgb,black)>=4.5)
        #expect(abs(ColorVision.typical.contrast(NightTint.standard.rgb,black)-6.85)<0.02)
        #expect(abs(ColorVision.protan.contrast(NightTint.brighter.rgb,black)-6.12)<0.02)
    }
    @Test func increaseContrastOrTheSwitchBrightensTheRed() {
        #expect(NyxPalette(nightVision:true,highContrast:false).red == .standard)
        #expect(NyxPalette(nightVision:true,highContrast:true).red == .brighter)
        #expect(NyxPalette(nightVision:true,highContrast:false,brighterRed:true).red == .brighter)
    }
    /// Hairlines and tracks reach 3:1 (WCAG 1.4.11) on black and on the panel, in all four palettes
    /// (starlight and night vision, each with and without Increase Contrast), for every eye in red. The
    /// colours are the palette's own (`NyxPalette.line` and `panel`, resolved as SwiftUI draws them,
    /// then through night vision's filter), so changing `line` changes what is measured.
    @Test func linesReachThreeToOne() {
        let environment=EnvironmentValues()
        /// A colour as it reaches the eye over a backdrop: composited by its opacity, then through
        /// night vision's grey-and-red filter (`NightVisionFilter`) when that is on.
        func seen(_ color: Color, over backdrop: SIMD3<Double>, red: NightTint?) -> SIMD3<Double> {
            let resolved=color.resolve(in: environment)
            let rgb=SIMD3(Double(resolved.red), Double(resolved.green), Double(resolved.blue)), alpha=Double(resolved.opacity)
            let composited=rgb*alpha+backdrop*(1-alpha)
            return red.map { $0.filtered(composited) } ?? composited
        }
        func opaque(_ color: Color) -> SIMD3<Double> {
            let resolved=color.resolve(in: environment)
            return SIMD3(Double(resolved.red), Double(resolved.green), Double(resolved.blue))
        }
        var measured=0
        for nightVision in [false, true] {
            for highContrast in [false, true] {
                let palette=NyxPalette(nightVision: nightVision, highContrast: highContrast)
                let red=nightVision ? palette.red : nil
                let visions: [ColorVision]=nightVision ? ColorVision.allCases : [.typical]
                for (name, backdrop) in [("black", SIMD3<Double>(0, 0, 0)), ("panel", opaque(palette.panel))] {
                    let ground=red.map { $0.filtered(backdrop) } ?? backdrop
                    let line=seen(palette.line, over: backdrop, red: red)
                    for vision in visions {
                        let ratio=vision.contrast(line, ground), what="line on \(name), night vision \(nightVision), high contrast \(highContrast), \(vision): \(ratio)"
                        // The standard red's line was 70% until 2026-12-15, 2.88:1 for protan eyes; 80% passes for every eye.
                        #expect(ratio >= 3, "\(what)")
                        measured+=1
                    }
                    // The control: the same measurement sees a line too faint to pass.
                    #expect(ColorVision.typical.contrast(seen(palette.ink.opacity(0.2), over: backdrop, red: red), ground) < 3)
                }
            }
        }
        #expect(measured == 16)
    }
    /// Marks that carry meaning and set their own strength (the sky arc's Sun, core, "Now" and darkness
    /// bar, the river's hover ring, field mode's horizon and reticle) reach 3:1 through night vision's
    /// red for every eye, on black and on the panel, in both reds, as `line` does: each is read from the
    /// function its drawing calls, so a mark put back at 70% (2.88:1 for protan eyes) fails here. The marks
    /// whose opacity is written where they are drawn go through `NyxPalette.legible`, measured at its floor;
    /// `drawnMarksNeverDimUnderTheLineInRed` holds each of them to it.
    @Test func meaningfulMarksReachThreeToOneInRed() {
        let marks: [(String, (NyxPalette) -> Double)] = [
            ("sky arc Sun", SkyArcInk.sun), ("sky arc core", SkyArcInk.core), ("sky arc Now", SkyArcInk.now),
            ("sky arc true darkness", SkyArcInk.darkness), ("a shower's best moment", SkyArcInk.best), ("river hover ring", TimeRiver.hoverRing),
            ("field horizon", CompassInk.horizon), ("field reticle", CompassInk.reticle),
            ("the faintest mark `legible` draws", { $0.legible(0) })]
        let grey=SIMD3<Double>(repeating:1)
        var measured=0
        for highContrast in [false, true] {
            for brighter in [false, true] {
                let palette=NyxPalette(nightVision:true,highContrast:highContrast,brighterRed:brighter)
                // The night panel as the filter leaves it (its grey through the red), and black.
                let panelGrey=0.2126*0.07+0.7152*0.008+0.0722*0.005
                for (ground, backdrop) in [("black", SIMD3<Double>(0,0,0)), ("panel", palette.red.rgb*panelGrey)] {
                    for (name, opacity) in marks {
                        let alpha=opacity(palette)
                        // Ink is white before the filter: composited over the backdrop's grey, then multiplied by the red.
                        let seen=palette.red.filtered(grey*alpha)+backdrop*(1-alpha)
                        for vision in ColorVision.allCases {
                            let ratio=vision.contrast(seen, backdrop)
                            #expect(ratio >= 3, "\(name) on \(ground), high contrast \(highContrast), brighter \(brighter), \(vision): \(ratio)")
                            measured+=1
                        }
                    }
                }
            }
        }
        #expect(measured == 2*2*2*9*ColorVision.allCases.count)
        // The control: the same measurement sees the old 70% fail for protan eyes in the standard red.
        let standard=NyxPalette(nightVision:true,highContrast:false)
        #expect(ColorVision.protan.contrast(standard.red.filtered(grey*0.7), .zero) < 3)
        // In starlight each mark keeps its own step: night vision alone lifts it.
        let starlight=NyxPalette(nightVision:false,highContrast:false)
        #expect(SkyArcInk.sun(starlight) == 0.55 && SkyArcInk.core(starlight) == 0.7 && CompassInk.reticle(starlight) == 0.6)
    }
    /// In the files that draw marks with a meaning, every ink or amber whose opacity is written in place
    /// either goes through `NyxPalette.legible`, stands at `line`'s 80% or more in red, or is one of the
    /// quiet layers below, each with why it may stay faint. A ring, tick or star put back at a raw 0.55
    /// reads well in starlight and vanishes in red, where nobody looks while building it.
    /// A quiet layer that is retuned, added or removed fails here too: its line below is checked again by eye.
    @Test func drawnMarksNeverDimUnderTheLineInRed() throws {
        let quiet: [String: [(opacity: String, why: String)]] = [
            "DesignSystem/Dial/CelestialGauge.swift": [
                ("(big ? 0.75 : 0.4)*twinkle*clear", "stars orbiting the dial"),
                ("0.6*glow", "glow of the models' range"),
                ("0.35*glow", "starlight only: in red the range is a hairline in full ink (`ModelRangeBand.hairline`)"),
                ("0.4+0.4*glow", "starlight only, as above")],
            "DesignSystem/Dial/NightRing.swift": [
                ("Self.twilightInk(contrast: palette.highContrast)", "laid over the track's `line`, which is 3:1 alone"),
                ("Self.darkInk(best: ring.best != nil, wash: ring.wash, contrast: palette.highContrast)", "laid over the same `line`"),
                ("0.28*glow", "glow of the best window"),
                ("(0.12+0.28*ring.moonlight)*glow", "glow of the Moon's hours, whose hairline goes through `legible`")],
            "DesignSystem/Dial/WeekStrip.swift": [],
            "DesignSystem/Map/SkyMapView.swift": [
                ("0.28", "background stars: the places around"),
                ("palette.highContrast ? 0.8 : 0.5", "constellation figures"),
                ("0.35+0.4*star.brightness", "halo of a star whose core goes through `legible`")],
            "DesignSystem/Map/WorldLand.swift": [
                ("coast*0.6", "map coasts"), ("fill*boost", "the land's fill"), ("min(0.6,coast*boost)", "map coasts")],
            "DesignSystem/Moon/MoonDisc.swift": [
                ("0.10+0.16*lit", "glow of the lit side"),
                ("0.22", "the tab icon's unlit disc: a template image, tinted by the system"),
                ("0.6", "the tab icon's limb, as above")],
            "DesignSystem/Sky/SkyArc.swift": [
                ("0.03", "moonlight's wash"), ("0.05+0.13*night.sky.moon.illumination", "moonlight's wash"),
                ("0.22", "moonlight's hatch"), ("0.55*fade", "background stars"),
                ("0.16*access.glow", "glow of the Milky Way's core, or of a meteor shower's radiant"), ("0.22*glow", "the core's glow in the legend"),
                ("0.22*glow", "the radiant's glow in the legend"),
                ("Self.bestLight*0.5*access.glow", "light of a shower's best moment, whose line goes through `legible`"),
                ("Self.bestLight*access.glow", "the same light, at the ground"), ("SkyArcPicture.bestLight*glow", "the same light in the legend"),
                ("0.5*access.glow", "halo of the radiant at that moment, round a dot in full amber")],
            "DesignSystem/Timeline/TimeRiver.swift": [
                ("0.18", "the river's fill, under its line"),
                ("strength", "the models' spread"), ("strength", "the models' spread"),
                ("0.45*access.glow", "glow of a peak"),
                ("0.55", "starlight only: in red the lens is solid with a rim in full ink (`NyxGlass.solid`)")],
            "Views/Field/FieldCompass.swift": [],
            "Views/Park/TonightSkyView.swift": [],
            "Views/Plan/CalendarView.swift": [
                ("palette.nightVision ? 0.05 : 0.1", "fill of the chosen night, whose outline goes through `legible`"),
                ("0.22*access.glow", "glow of a new moon window")],
            "Views/Tonight/TonightMapView.swift": [("0.35*access.glow*lit", "glow of a place")],
            "Views/Tonight/WeekAcrossParks.swift": [("palette.nightVision ? 0.05 : 0.08", "fill behind the best night, which is ringed")]]
        let app=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path:"Nyx")
        for (file, layers) in quiet {
            let source=try String(contentsOf:app.appending(path:file),encoding:.utf8)
            #expect(Self.faintInks(in:source) == layers.map(\.opacity).sorted(), "\(file): an ink that may fall under 3:1 in red. Draw it through `palette.legible`, or list it above with why it may stay faint.")
        }
        // A file that starts drawing such marks joins the list.
        let files=try #require(FileManager.default.enumerator(at:app,includingPropertiesForKeys:nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 100)
        for file in files where try String(contentsOf:file,encoding:.utf8).contains("palette.legible(") {
            #expect(quiet.keys.contains { file.path.hasSuffix("/Nyx/"+$0) }, "\(file.lastPathComponent) draws marks through `legible` and is not in the list")
        }
        // The reader itself: what it passes, and the ways a mark has been drawn too faint.
        #expect(Self.faintInks(in:"""
            palette.ink.opacity(palette.legible(0.55)); palette.ink.opacity(0.85); palette.accent.opacity(0)
            palette.accent.opacity(palette.highContrast ? 1 : 0.8); palette.ink.opacity(palette.nightVision ? 1 : 0.86)
            palette.ink.opacity(SkyArcInk.sun(palette)) // palette.ink.opacity(0.1)
            """) == [])
        #expect(Self.faintInks(in:"palette.ink.opacity(0.55); palette.accent.opacity(0.75*(a+b)); palette.ink.opacity(palette.highContrast ? 0.85 : 0.7); palette.ink.opacity(palette.nightVision ? 0.7 : 1)")
                == ["0.55", "0.75*(a+b)", "palette.highContrast ? 0.85 : 0.7", "palette.nightVision ? 0.7 : 1"])
    }
    /// The opacities given to `palette.ink` and `palette.accent` in `source` that may be under `line`'s in
    /// red, sorted: all but a gradient's clear end (0), `legible`, the functions `meaningfulMarksReachThreeToOneInRed`
    /// and `ticksLitForTrueDarknessAreBrighterThanUnlitOnes` measure, and plain numbers high enough.
    static func faintInks(in source:String)->[String] {
        let measured=["palette.legible(","SkyArcInk.","TimeRiver.hoverRing(","Self.litTick("]
        let floor=NyxPalette.lineOpacity(nightVision:true,highContrast:false)
        let code=NoNetworkInTestsTests.blankingCommentsAndStrings(source)
        return code.matches(of:#/palette\.(?:ink|accent)\.opacity\(/#).compactMap { match -> String? in
            var depth=1
            let opacity=String(code[match.range.upperBound...].prefix { character in
                if character == "(" { depth+=1 } else if character == ")" { depth-=1 }
                return depth>0
            })
            if opacity == "0" || measured.contains(where:{ opacity.contains($0) }) { return nil }
            // Only what is drawn in red counts: "palette.nightVision ? 1 : 0.86" is 1 there.
            var red=opacity
            if let choice=opacity.wholeMatch(of:#/palette\.nightVision \? (.+?) : .+/#) { red=String(choice.1) }
            let values=red.replacing("palette.highContrast ?",with:"").split(separator:":").map { Double($0.trimmingCharacters(in:.whitespaces)) }
            return values.allSatisfy { ($0 ?? 0)>=floor } ? nil : opacity
        }.sorted()
    }
    /// The night ring's hour ticks lit for true darkness are brighter than the unlit ones (`line`) in every
    /// look, or the ring would say the opposite of the sky; a lit midnight is never dimmer than its neighbours.
    @Test func ticksLitForTrueDarknessAreBrighterThanUnlitOnes() {
        for nightVision in [false, true] {
            for highContrast in [false, true] {
                let palette=NyxPalette(nightVision:nightVision,highContrast:highContrast)
                let unlit=NyxPalette.lineOpacity(nightVision:nightVision,highContrast:highContrast)
                let hour=NightTrack.litTick(palette,midnight:false), midnight=NightTrack.litTick(palette,midnight:true)
                #expect(hour > unlit && midnight >= hour, "night vision \(nightVision), high contrast \(highContrast)")
            }
        }
    }
    /// Separators (`rule`) are decoration: through night vision's red a step under `line` (meaning) and
    /// under secondary text, so the words stay brighter than the rules between them; in starlight and
    /// under Increase Contrast the same as `line`.
    @Test func rulesStayUnderLinesInRed() {
        let environment=EnvironmentValues()
        func alpha(_ color: Color) -> Double { Double(color.resolve(in: environment).opacity) }
        for highContrast in [false, true] {
            let night=NyxPalette(nightVision:true,highContrast:highContrast)
            #expect(alpha(night.rule) < alpha(night.line), "high contrast \(highContrast)")
            #expect(alpha(night.rule) < NyxPalette.mutedOpacity(nightVision:true,highContrast:highContrast))
            let day=NyxPalette(nightVision:false,highContrast:highContrast)
            #expect(abs(alpha(day.rule)-alpha(day.line)) < 1e-6, "starlight, high contrast \(highContrast)")
        }
    }
    /// Tonight's sky's star names are footnote text: 4.5:1 on black in every palette, through the
    /// night-vision red for every eye at the planets' 0.96, and through the brighter red for every eye.
    @Test func skyStarNamesReachFourAndAHalf() {
        let starlight=SIMD3(0.961,0.945,0.902), black=SIMD3<Double>(0,0,0)
        #expect(ColorVision.typical.contrast(starlight*PanoramaCanvas.starNameOpacity(nightVision:false,highContrast:false),black)>=4.5)
        for vision in ColorVision.allCases {
            #expect(vision.contrast(NightTint.standard.rgb*PanoramaCanvas.starNameOpacity(nightVision:true,highContrast:false),black)>=4.5, "\(vision)")
        }
        // The 0.7 that reads well in starlight would not in red.
        #expect(ColorVision.typical.contrast(NightTint.standard.rgb*0.7,black)<4.5)
        for vision in ColorVision.allCases {
            #expect(vision.contrast(NightTint.brighter.rgb*PanoramaCanvas.starNameOpacity(nightVision:true,highContrast:true),black)>=4.5, "\(vision)")
        }
    }
    /// Field mode never raises the screen, dims to 12%, or 20% for people who need more light, and
    /// "Keep my brightness" leaves it alone.
    @Test func fieldBrightnessFloor() {
        #expect(FieldSession.dimmed(from:0.8,legible:false,keep:false)==0.12)
        #expect(FieldSession.dimmed(from:0.8,legible:true,keep:false)==0.2)
        #expect(FieldSession.dimmed(from:0.05,legible:true,keep:false)==0.05)
        #expect(FieldSession.dimmed(from:nil,legible:false,keep:false)==0.12)
        #expect(FieldSession.dimmed(from:0.8,legible:false,keep:true)==nil)
    }

    // MARK: Park rows

    @Test func parkRowSaysNameScoreBandThenClosure() throws {
        let zion=try park("zion"), tonight=try night(zion,"2026-10-10")
        let plain=tonight.spokenRow(closure:nil)
        #expect(plain.hasPrefix(zion.shortName+". Darkness score \(tonight.score.value), \(tonight.score.band.label)."))
        #expect(!plain.contains("Closure") && !plain.contains("  ") && !plain.contains(zion.region))
        let closed=tonight.spokenRow(closure:"Kolob Canyons Road closed")
        #expect(closed.hasSuffix("Closure alert: Kolob Canyons Road closed"))
        let more=ParkRow.moreContent(night:tonight,closure:"Kolob Canyons Road closed",week:[tonight],stepFree:true)
        #expect(more.first == ParkRowContent.Item(label:"Closure alert",value:"Kolob Canyons Road closed",high:true))
        #expect(more.dropFirst().allSatisfy { !$0.high })
        #expect(more.contains { $0.label=="Step-free viewing" } && more.contains { $0.label=="Clouds" })
        #expect(!ParkRow.moreContent(night:tonight,closure:nil,week:[],stepFree:false).contains { $0.high })
    }

    // MARK: The Moon by name

    @Test func moonLabelsLeadWithThePhase() throws {
        let jotr=try park("jotr")
        // Oct 2026: new moon Oct 10, full Oct 26. Oct 14: a waxing crescent; Oct 31: waning gibbous.
        let crescent=engine.moonGeometry(for:jotr,at:try date("2026-10-14T03:00:00Z"))
        #expect(crescent.waxing == true && crescent.phase?.name == "Waxing crescent")
        #expect(MoonView.label(crescent).hasPrefix("Waxing crescent, ") && MoonView.label(crescent).contains("percent lit, lit from the"))
        let gibbous=engine.moonGeometry(for:jotr,at:try date("2026-10-31T09:00:00Z"))
        #expect(gibbous.waxing == false && gibbous.phase?.name == "Waning gibbous")
        // A morph between nights knows no direction and says "Moon".
        let morph=MoonGeometry(phaseAngle:1,brightLimb:0,north:0,librationLongitude:0,librationLatitude:0)
        #expect(MoonView.label(morph).hasPrefix("Moon, "))
        #expect(MoonDisc.label(illumination:0.34,waxing:true)=="Waxing crescent, 34 percent lit")
        #expect(MoonDisc.label(illumination:1,waxing:false).hasPrefix("Full moon"))
    }

    // MARK: Feel tonight

    @Test func feelTonightFollowsTheNight() throws {
        let jotr=try park("jotr"), tonight=try night(jotr,"2026-11-12")
        let sound=NightSonification(park:jotr,sky:tonight.sky)
        let touch=NightTouch(sound)
        #expect(touch.duration==24 && touch.hum.count==48)
        #expect(touch.hum.allSatisfy { $0>=0.12 && $0<=1 })
        // Faint at dusk and dawn, strongest in true darkness.
        let middle=touch.hum[touch.hum.count/2]
        #expect(middle>touch.hum[0]+0.3 && middle>touch.hum[touch.hum.count-1]+0.3)
        // A tap for each moonrise and moonset, at the same moment as the sound's pulse, scaled to 24 s.
        let pulses=sound.cues.filter { $0.sound == .pulseRising || $0.sound == .pulseFalling }
        #expect(touch.taps.count==pulses.count)
        #expect(zip(touch.taps,pulses).allSatisfy { abs($0.time-$1.offset*2)<1e-9 && $0.sharpness==1 })
        #expect(touch.swells.count==sound.cues.filter { $0.sound == .chime }.count)
        #expect(touch.swells.allSatisfy { $0.time>=0 && $0.time+$0.duration<=24 })
        #expect(touch.opening.contains("24 seconds of touch"))
        // Moonlight softens it; a dark sky without the Moon is the strongest.
        #expect(NightTouch.strength(darkness:1,moonlight:0)==1 && NightTouch.strength(darkness:1,moonlight:1)<0.6 && NightTouch.strength(darkness:0,moonlight:0)==0.12)
        // Core Haptics allows 16 points a curve: the hum is split, sharing joins.
        let curves=MoonHaptics.humCurves(touch)
        #expect(curves.allSatisfy { $0.controlPoints.count<=16 } && curves.count==4)
    }

    // MARK: Where to look by sound

    @Test func beaconSitsWhereTheTargetIs() {
        let ahead=BeaconGeometry.position(targetAltitude:0,targetAzimuth:180,facingAzimuth:180)
        #expect(abs(ahead.x)<1e-9 && abs(ahead.y)<1e-9 && abs(ahead.z+2)<1e-9)
        // Facing north, a target due east is to the right; due south is behind.
        #expect(BeaconGeometry.position(targetAltitude:0,targetAzimuth:90,facingAzimuth:0).x>1.9)
        #expect(BeaconGeometry.position(targetAltitude:0,targetAzimuth:180,facingAzimuth:0).z>1.9)
        // High targets are above; looking up brings them ahead.
        let high=BeaconGeometry.position(targetAltitude:60,targetAzimuth:0,facingAzimuth:0)
        #expect(high.y>1.5)
        #expect(BeaconGeometry.offAxis(targetAltitude:60,targetAzimuth:0,facingAzimuth:0,facingAltitude:60)<1)
        #expect(abs(BeaconGeometry.offAxis(targetAltitude:0,targetAzimuth:90,facingAzimuth:0)-90)<1e-6)
        // The pulse quickens as you turn toward it.
        #expect(BeaconGeometry.rate(offAxis:0)==1.8 && BeaconGeometry.rate(offAxis:180)==1 && BeaconGeometry.rate(offAxis:30)>BeaconGeometry.rate(offAxis:90))
        let samples=BeaconGeometry.pulse(frequency:BeaconGeometry.frequency,sampleRate:8000)
        #expect(samples.count==7200 && samples.allSatisfy { abs($0)<=0.5 })
    }
    @Test func beaconChoosesTheCoreThenPlanetsThenTheMoon() {
        func target(_ id:String,_ kind:FieldSkyTarget.Kind,_ altitude:Double,_ magnitude:Double=0)->FieldSkyTarget {
            FieldSkyTarget(id:id,kind:kind,name:id,altitude:altitude,azimuth:180,magnitude:magnitude)
        }
        #expect(BeaconGeometry.automatic([target("moon",.moon,40),target("core",.core,20),target("jupiter",.planet,50,-2.5)])?.id=="core")
        #expect(BeaconGeometry.automatic([target("moon",.moon,40),target("core",.core,-5),target("mars",.planet,30,0.5),target("jupiter",.planet,50,-2.5)])?.id=="jupiter")
        #expect(BeaconGeometry.automatic([target("moon",.moon,40),target("core",.core,-5)])?.id=="moon")
        #expect(BeaconGeometry.automatic([target("moon",.moon,-3),target("core",.core,-5)]) == nil)
    }

    // MARK: Journal photo descriptions

    @Test func photoDescriptionsAreKeptInOrder() async throws {
        let opened=JournalStore.open(inMemory:true)
        let container=try #require(opened.container)
        let context=ModelContext(container)
        let editor=JournalEditorModel(defaults: isolatedDefaults())
        editor.photos=[Data([1]),Data([2]),Data([3])]
        #expect(editor.descriptions==["","",""])
        editor.descriptions=["A ridge at dusk","","Two people beside a telescope"]
        editor.suggestions[2]="Suggested text"
        editor.removePhoto(at:1)
        #expect(editor.descriptions==["A ridge at dusk","Two people beside a telescope"] && editor.suggestions[1]=="Suggested text")
        // A suggestion is never saved by itself.
        #expect(await editor.save(context:context,existing:nil))
        let entry=try #require(try context.fetch(FetchDescriptor<JournalEntry>()).first)
        #expect(entry.orderedPhotos.map(\.altText)==["A ridge at dusk","Two people beside a telescope"])
        editor.useSuggestion(1)
        #expect(editor.descriptions[1]=="Suggested text" && editor.suggestions[1] == nil)
        // Reopened, the descriptions come back beside their photos.
        let reopened=JournalEditorModel(entry:entry, defaults: isolatedDefaults())
        #expect(reopened.descriptions==["A ridge at dusk","Two people beside a telescope"])
        #expect(JournalPhotoLabel.text("  ",index:0)=="Journal photo 1" && JournalPhotoLabel.text("A ridge",index:1)=="Photo: A ridge")
    }
    @Test func suggestionsAreOneCalmLine() {
        #expect(PhotoDescriber.clean("\"A ridge under stars!\"\nMore text")=="A ridge under stars.")
        #expect(PhotoDescriber.clean("ok") == nil)
        #expect((PhotoDescriber.clean(String(repeating:"a",count:400))?.count ?? 0)==160)
    }

    // MARK: Bortle on iOS 26

    @Test func bortleIsSpelledPhoneticallyBeforeIOS27() {
        let text="Bortle estimate, class 2 of 9. Bortle is a scale."
        let found=NyxSpeech.phoneticAnnotations(in:text)
        #expect(found.count==2 && found.allSatisfy { text[$0.range]=="Bortle" && $0.ipa=="ˈbɔɹtəl" })
        let attributed=SpokenText.phonetic(text)
        let marked=attributed.runs.filter { $0.accessibilitySpeechPhoneticNotation != nil }
        #expect(marked.count==2 && marked.allSatisfy { String(attributed[$0.range].characters)=="Bortle" })
        #expect(NyxSpeech.phoneticAnnotations(in:"Darkness score 94").isEmpty)
        // The SSML path keeps the same IPA.
        #expect(NyxSpeech.pronunciations.first { $0.word=="Bortle" }?.ssml.contains(NyxSpeech.bortleIPA) == true)
    }

    // MARK: Assistive Access

    @Test func assistiveCardSaysOneWordAndOneTime() throws {
        let jotr=try park("jotr"), tonight=try night(jotr,"2026-10-10")
        #expect(AssistiveParkCard.word(tonight)==AssistiveParkCard.sentence(tonight.score.band))
        let estimate=try night(jotr,"2026-10-10",forecast:false)
        #expect(AssistiveParkCard.word(estimate)==AssistiveParkCard.sentence(estimate.score.band)+", clouds not known yet")
        // Never a farewell: no band reads as "Good night".
        for band in ScoreBand.allCases { #expect(AssistiveParkCard.sentence(band).hasSuffix(" night for stars") && !AssistiveParkCard.sentence(band).hasPrefix("Good night")) }
        #expect(AssistiveParkCard.sentence(.good)=="A good night for stars")
        let dark=try #require(tonight.sky.darkStart)
        #expect(AssistiveParkCard.darkLine(tonight)=="Dark from \(jotr.time(dark))")
        // Midsummer in Denali: no true darkness, said plainly.
        let dena=try park("dena"), june=try night(dena,"2026-06-21")
        #expect(AssistiveParkCard.darkLine(june)==SkyConditions.noDarknessMessage(tonight:true))
    }

    // MARK: Sky map order

    @Test func skyMapStarsReadWestToEast() {
        let stars=[("c",0.8,0.2),("a",0.1,0.5),("b",0.4,0.9),("b2",0.4005,0.1)].map { SkyMapContent.Star(id:$0.0,point:CGPoint(x:$0.1,y:$0.2),brightness:1,label:$0.0) }
        #expect(SkyMapView.geographic(stars).map(\.id)==["a","b2","b","c"])
    }
}
