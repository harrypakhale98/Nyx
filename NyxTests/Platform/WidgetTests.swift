import AlarmKit
import Foundation
import Testing
import WidgetKit
import SwiftUI
@testable import Nyx

/// What the widgets and the field alarm's Live Activity say outside the app: a park's closure in
/// every Tonight family (the Lock Screen and the small widget show only its mark, so VoiceOver
/// must say it whole), the Moon's Lock Screen rectangle, and a snoozed alarm's states.
@MainActor @Suite struct WidgetTests {
    private let now = Date(timeIntervalSince1970: 1_791_158_400) // 2026-10-05 00:00 UTC
    private let closure = "Keys View Road closed at night"

    @Test func everyFamilySpeaksTheClosureWholeAfterTheScore() throws {
        var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("jotr")], forecasts: [:], closuresUpdated: now), large: true)
        var entry = builder.entry(at: now)
        let night = try #require(entry.night)
        var families: [WidgetFamily] = [.accessoryInline, .accessoryCircular, .accessoryRectangular, .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        for family in families {
            entry.closure = nil
            let plain = TonightWidgetView.summary(night, entry: entry, family: family)
            #expect(!plain.contains("Closure alert"), "\(family)")
            entry.closure = closure
            let spoken = TonightWidgetView.summary(night, entry: entry, family: family)
            #expect(spoken.contains("Closure alert: \(closure)"), "\(family)")
            // The place and score are said first, the closure second, before what the score rests on,
            // and the closure adds to the summary without replacing anything.
            let lead = "\(night.park.shortName), \(night.score.value) out of 100, \(night.score.band.label)."
            #expect(spoken.hasPrefix(lead + " Closure alert: \(closure)."), "\(family)")
            #expect(spoken.replacingOccurrences(of: " Closure alert: \(closure).", with: "") == plain, "\(family)")
        }
    }

    @Test func moonRectangleNamesThePhaseTheLightAndTheNextRiseOrSetInParkTime() throws {
        let jotr = try park("jotr")
        var parkTime = Date.FormatStyle.dateTime.hour().minute()
        parkTime.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        for step in 0..<16 {
            let date = now.addingTimeInterval(Double(step)*11*3600)
            let moon = MoonNow(at: date, park: jotr)
            let text = MoonRectangleText(moon: moon, park: jotr, locale: Locale(identifier: "en_US"))
            #expect(text.phase == moon.phase.name)
            #expect(text.lit == "\(moon.phase.percentLit)% lit")
            let next = try #require(moon.next)
            let time = next.date.formatted(parkTime)
            #expect(text.shortEvent == (next.rises ? "Rises \(time)" : "Sets \(time)"), "\(step)")
            #expect(text.event == (next.rises ? "Rises \(time) · Joshua Tree" : "Sets \(time) · Joshua Tree"), "\(step)")
        }
    }

    /// On a device whose clock is not the park's, the Moon's time carries the park's short zone (as
    /// the watch writes it), and VoiceOver hears the park's time, then whose time it is.
    @Test func moonWordsMarkTheParkZoneOnAnotherClock() throws {
        let jotr = try park("jotr"), denver = try #require(TimeZone(identifier: "America/Denver")), en = Locale(identifier: "en_US")
        let moon = MoonNow(at: now, park: jotr), next = try #require(moon.next)
        let plain = MoonRectangleText(moon: moon, park: jotr, locale: en)
        #expect(MoonRectangleText(moon: moon, park: jotr, locale: en, device: jotr.timeZone) == plain)
        let away = MoonRectangleText(moon: moon, park: jotr, locale: en, device: denver)
        let zoned = jotr.timeZone.clockTime(next.date, zoned: true, locale: en)
        #expect(zoned == jotr.time(next.date)+" PDT")
        #expect(away.shortEvent == (next.rises ? "Rises \(zoned)" : "Sets \(zoned)"))
        #expect(away.event == (next.rises ? "Rises \(zoned) · Joshua Tree" : "Sets \(zoned) · Joshua Tree"))
        #expect(away.spoken == plain.spoken+" Times in \(jotr.timeZoneName).")
        #expect(away.zoned && !plain.zoned)
        #expect(jotr.zonedTime(next.date) == jotr.timeZone.clockTime(next.date, zoned: jotr.keepsOtherTime(at: next.date)))
    }

    /// The Moon widget gives tonight's Moon the figure the Tonight widget gives it (the night's), while
    /// up or down and the next rise or set stay live; without a place, the phase right now.
    @Test func moonWidgetShowsTheNightsLightAsTheTonightWidgetDoes() throws {
        let jotr = try park("jotr"), engine = AstronomyEngine()
        for step in 0..<12 {
            let date = now.addingTimeInterval(Double(step)*5*3600)
            let entry = MoonEntry(date: date, park: jotr, nightVision: false)
            let night = try #require(entry.night)
            #expect(entry.moon.phase.percentLit == engine.conditions(for: jotr, on: night).moon.percentLit, "\(step)")
            let live = MoonNow(at: date, park: jotr)
            #expect(entry.moon.isUp == live.isUp && entry.moon.next == live.next, "\(step)")
        }
        #expect(MoonEntry(date: now, park: nil, nightVision: false).moon.phase.percentLit == engine.moonPhase(at: now).percentLit)
    }
    /// The Moon widget redraws a second past sunrise, as the Tonight widget does, so it never shows
    /// last night's Moon beside the Tonight widget's new night.
    @Test func moonWidgetTurnsOverToTheNewNightAtSunrise() throws {
        let jotr = try park("jotr")
        let (dates, end) = MoonEntry.moments(from: now, park: jotr)
        let turnovers = jotr.nightTurnovers(from: now, to: end)
        #expect(!turnovers.isEmpty && turnovers.allSatisfy(dates.contains))
        let turnover = try #require(turnovers.first)
        #expect(MoonEntry(date: turnover, park: jotr, nightVision: false).night != MoonEntry(date: turnover.addingTimeInterval(-60), park: jotr, nightVision: false).night)
        #expect(MoonEntry.moments(from: now, park: nil).dates.count == 25)
    }

    /// A timeline's entries share one set of nights (`MoonNights`) and say exactly what each entry
    /// working out its own nights says, in every park including the far north and the south.
    @Test func moonTimelineSharesItsNightsWithoutChangingAnEntry() throws {
        for id in ["jotr", "gaar", "npsa"] {
            let place = try park(id), nights = MoonNights(park: place)
            let shared = MoonEntry.moments(from: now, park: place, nights: nights)
            #expect(shared.dates == MoonEntry.moments(from: now, park: place).dates, "\(id)")
            for date in shared.dates {
                let alone = MoonEntry(date: date, park: place, nightVision: false), kept = MoonEntry(date: date, park: place, nightVision: false, nights: nights)
                #expect(kept.moon.next == alone.moon.next && kept.moon.isUp == alone.moon.isUp && kept.night == alone.night, "\(id) \(date)")
            }
        }
    }
    @Test func moonRectangleFollowsTheReadersPercentAndSaysNoEventItCannotKnow() throws {
        let gaar = try park("gaar")
        let moon = MoonNow(at: now, park: nil)
        // The reader's own percent style: "42 %" in French, never the English "42%".
        let french = MoonRectangleText(moon: moon, park: nil, locale: Locale(identifier: "fr_FR"))
        #expect(french.lit.hasPrefix("\(moon.phase.percentLit)") && french.lit != "\(moon.phase.percentLit)% lit")
        // Without a park there is no rise or set; far north, the Moon may neither rise nor set for days.
        #expect(french.event == nil && french.shortEvent == nil)
        let north = MoonRectangleText(moon: MoonNow(at: now, park: gaar, events: []), park: gaar)
        #expect(north.event == nil && north.shortEvent == nil && north.phase == moon.phase.name)
    }

    @Test func aSnoozedAlarmSaysWhatItIsDoingAndHoldsItsTimeWhenPaused() {
        let fire = now.addingTimeInterval(540)
        let snoozing = FieldAlarmStatus(.countdown(.init(totalCountdownDuration: 540, previouslyElapsedDuration: 0, startDate: now, fireDate: fire)))
        let paused = FieldAlarmStatus(.paused(.init(totalCountdownDuration: 540, previouslyElapsedDuration: 170)))
        let ringing = FieldAlarmStatus(.alert(.init(time: .init(hour: 19, minute: 42))))
        #expect(snoozing.phase == .snoozing(fire: fire))
        #expect(paused.phase == .paused(left: 370))
        #expect(ringing.phase == .ringing)
        // AlarmKit's own titles where Nyx set them; Nyx's words where it did not.
        #expect(snoozing.line(countdownTitle: "Snoozing", pausedTitle: nil, park: "Joshua Tree") == "Snoozing · Joshua Tree")
        #expect(paused.line(countdownTitle: "Snoozing", pausedTitle: nil, park: "Joshua Tree") == "Snooze paused · Joshua Tree")
        #expect(paused.word(countdownTitle: nil, pausedTitle: "Held") == "Held")
        #expect(ringing.line(countdownTitle: "Snoozing", pausedTitle: nil, park: "Joshua Tree") == "Joshua Tree")
        // Under a title that already names the park, the park is not said again.
        let title = "True darkness at Joshua Tree"
        #expect(snoozing.line(countdownTitle: "Snoozing", pausedTitle: nil, park: "Joshua Tree", title: title) == "Snoozing")
        #expect(ringing.line(countdownTitle: "Snoozing", pausedTitle: nil, park: "Joshua Tree", title: title).isEmpty)
        #expect([snoozing, paused, ringing].map(\.symbol) == ["zzz", "pause.fill", "alarm"])
        // A paused snooze's time is rounded up, never down to nothing, and never negative.
        #expect(FieldAlarmStatus.left(370) == "7 min")
        #expect(FieldAlarmStatus.left(0) == "1 min")
        #expect(FieldAlarmStatus(.paused(.init(totalCountdownDuration: 60, previouslyElapsedDuration: 90))).phase == .paused(left: 0))
    }

    /// In night vision the widget's real stars are drawn in the red itself: no window filter reaches a
    /// widget, so a star's own white, blue or orange tint would show. Rendered and read pixel by pixel.
    @Test func widgetStarsAreRedInNightVision() throws {
        var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("jotr")], forecasts: [:]), large: true)
        let night = try #require(builder.entry(at: now).night)
        func pixels(nightVision: Bool) throws -> [(r: Double, g: Double, b: Double)] {
            let look = NightLook(nightVision: nightVision)
            let renderer = ImageRenderer(content: WidgetSky(seed: "jotr", ink: look.ink, night: night, nightVision: nightVision)
                .frame(width: 340, height: 160).background(Color.black))
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            let width = image.width, height = image.height
            var data = [UInt8](repeating: 0, count: width*height*4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width*4,
                                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return stride(from: 0, to: data.count, by: 4).compactMap { i in
                let (r, g, b) = (Double(data[i]), Double(data[i+1]), Double(data[i+2]))
                return r+g+b > 40 ? (r, g, b) : nil
            }
        }
        let red = try pixels(nightVision: true), plain = try pixels(nightVision: false)
        #expect(red.count > 50 && plain.count > 50)
        // The red is (1, 0.36, 0.25): every lit pixel keeps that balance, with room for antialiasing.
        #expect(red.allSatisfy { $0.g <= $0.r*0.5+4 && $0.b <= $0.r*0.4+4 })
        // Without night vision the same sky has white and blue-white stars, so the check can fail.
        #expect(plain.contains { $0.g > $0.r*0.8 })
    }

}
