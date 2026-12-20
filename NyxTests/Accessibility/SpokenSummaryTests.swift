import Foundation
import SwiftUI
import Testing
@testable import Nyx

/// `Night.spokenSummary` gathers the sentences that say a night's score. Each style must say exactly
/// what its surface said before, under the same String Catalog key: every oracle below is the
/// inline expression the surface used, copied unchanged. The night look's colours keep their values.
@MainActor struct SpokenSummaryTests {
    let engine=AstronomyEngine()
    /// A real sky on `iso`'s evening at the park, with a hand-set score and cloud basis.
    func night(_ id: String, _ iso: String, _ value: Int, _ basis: CloudBasis, usual: Double?=nil, moonAndDarkOnly: Bool=false) throws -> Night {
        let place=try park(id)
        let sky=engine.conditions(for: place, on: try #require(TripDay(iso: iso)).evening(in: place))
        let score=DarknessScore(value: value, moonPoints: 30, cloudPoints: moonAndDarkOnly ? nil : 20, bortlePoints: 17.5, lengthPoints: 12, basis: basis)
        // The month's share of clear nights from the bundled climate, as `NightPlanner.night` keeps it.
        let clear=usual == nil ? nil : CloudClimate.shared.typical(place, on: sky.evening)?.clear
        return Night(park: place, sky: sky, score: score, cloudCover: basis == .forecast ? 5 : nil, forecastUpdated: nil, usualCloud: usual, usualClear: clear)
    }
    /// A forecast, an early look, the usual clouds, Moon and darkness only, and two nights without true darkness.
    func fixtures() throws -> [Night] {
        [try night("arch", "2026-10-08", 94, .forecast),
         try night("arch", "2026-10-20", 81, .blended(weight: 0.5, leadDays: 8.4)),
         try night("arch", "2026-11-10", 73, .usual, usual: 30),
         try night("jotr", "2026-11-12", 66, .usual, moonAndDarkOnly: true),
         try night("dena", "2026-06-21", 35, .forecast),
         try night("dena", "2026-06-22", 30, .usual, usual: 60)]
    }

    @Test func fixturesCoverEveryBasisAndNoDarkness() throws {
        let nights=try fixtures()
        #expect(nights.contains { $0.basis == .forecast } && nights.contains { $0.basis.isEarlyLook } && nights.contains { $0.basis == .usual })
        #expect(nights.contains { $0.usualCloud == nil && $0.basis == .usual } && nights.contains { $0.sky.darkHours == 0 })
        #expect(nights.contains { $0.typicalClouds != nil })
    }
    /// The time river, the calendar's list, the widget and the chart.
    @Test func screenSentencesAreUnchanged() throws {
        for night in try fixtures() {
            let clouds=night.basisCaption(typical:true) ?? String(localized:"Includes cloud forecast.")
            #expect(night.spokenSummary(.river) == String(localized:"\(night.park.dayLabel(night.id)), \(night.score.value) out of 100, \(night.score.band.label). \(clouds)"))
            for name in [nil, "Lunar eclipse"] as [String?] {
                // The event is its own sentence after the caption's full stop: never "forecast.. Lunar eclipse".
                #expect(night.spokenSummary(.calendar(event: name)) == Sentences.join([String(localized:"\(night.park.dayLabel(night.id)), \(night.score.value) out of 100, \(night.score.band.label). \(clouds)"), name.map(Sentences.end) ?? ""]))
                #expect(!night.spokenSummary(.calendar(event: name)).contains(".."))
            }
            // A night with no true darkness says so right after its score (round 1, I2), as the iPhone's screens do.
            let noDarkness=night.sky.darkHours==0 ? " "+SkyConditions.noDarknessMessage(tonight: true) : ""
            #expect(night.widgetSummary(closure: nil) == "\(night.park.shortName), \(night.score.value) out of 100, \(night.score.band.label).\(noDarkness) \(night.basisCaption() ?? "Includes cloud forecast.")")
            #expect(night.spokenSummary(.chartBest) == String(localized:"Best night: \(night.park.dayLabel(night.id)), \(night.score.value) out of 100, \(night.score.band.label)."))
            // Siri's card says what the clouds rest on with the band (2.0 design review): "Excellent, usual clouds".
            #expect(night.spokenSummary(.snippet) == String(localized:"\(night.park.shortName) tonight: \(night.score.value) out of 100, \(night.bandWithBasis). \(night.sky.moon.name), \(night.sky.moon.percentLit) percent lit."))
        }
        // The calendar's list reads in English as the time river does, under its own key.
        let first=try #require(try fixtures().first)
        #expect(first.spokenSummary(.calendar(event: nil)) == first.spokenSummary(.river))
        #expect(first.spokenSummary(.river) == "\(first.park.dayLabel(first.id)), 94 out of 100, Pristine. Includes cloud forecast.")
    }
    /// The widget's and complications' summary of a night with no true darkness says so, after the
    /// score and any closure, for tonight and for a night ahead (round 1, I2); a night with true
    /// darkness never does.
    @Test func widgetSummarySaysNoTrueDarkness() throws {
        let polar=try night("dena", "2026-06-21", 35, .forecast)
        #expect(polar.sky.darkHours==0)
        let name=polar.park.shortName
        #expect(polar.widgetSummary(closure: nil) == "\(name), 35 out of 100, Poor. No true darkness tonight at this latitude. Includes cloud forecast.")
        let ahead=polar.widgetSummary(closure: "Park Road closed", ahead: true)
        #expect(ahead == "\(name), \(polar.park.dayLabel(polar.id)): 35 out of 100, Poor. Closure alert: Park Road closed. No true darkness on this night at this latitude. Includes cloud forecast.")
        let dark=try night("arch", "2026-10-08", 94, .forecast)
        #expect(dark.sky.darkHours>0 && !dark.widgetSummary(closure: nil).contains("true darkness"))
    }
    /// "Find the best night" by voice alone, where no night searched has true darkness: it opens with
    /// that, as the answer on screen does, instead of naming a Poor night as if it were dark (round 1, B2).
    @Test func voiceOnlyBestNightSaysNoTrueDarkness() throws {
        let polar=try night("dena", "2026-06-22", 30, .usual, usual: 60)
        let answer=BestNightSearch.Answer(nights: [polar], count: 14)
        #expect(answer.noDarkness)
        let spoken=BestNightSearch.dialog(answer, voiceOnly: true)
        #expect(spoken.hasPrefix("No true darkness at \(polar.park.shortName) in the next 14 nights. The best is "))
        #expect(spoken == BestNightSearch.dialog(answer, voiceOnly: false))
        // A best night among nights that have true darkness is named as before.
        let dark=try night("arch", "2026-10-08", 94, .forecast)
        #expect(BestNightSearch.dialog(BestNightSearch.Answer(nights: [dark], count: 14), voiceOnly: true).hasPrefix("\(dark.park.programDate(dark.park.isoDay(dark.id))) at Arches: 94, Pristine."))
    }
    /// The trip planner's row, shared text and calendar notes.
    @Test func tripSentencesAreUnchanged() throws {
        for night in try fixtures() {
            let park=night.park, reason=TripPlanner.reason(night)
            #expect(night.spokenSummary(.dayWithBasis) == String(localized:"\(park.dayLabel(night.id)), \(night.score.value) out of 100, \(night.bandWithBasis)"))
            #expect(night.spokenSummary(.scoreWithBasis) == String(localized:"\(night.score.value) out of 100, \(night.bandWithBasis)"))
            #expect(night.spokenSummary(.tripLine(reason: reason)) == String(localized:"\(park.dayLabel(night.id)): \(park.shortName), \(night.score.value) out of 100, \(night.bandWithBasis). \(reason)."))
            #expect(night.spokenSummary(.stayNote(reason: reason)) == String(localized:"\(park.dayLabel(night.id)): darkness score \(night.score.value) out of 100 (\(night.bandWithBasis)). \(reason)."))
            let note=night.score.hasForecast
                ? String(localized:"Darkness score \(night.score.value) out of 100 (\(night.score.band.label)), with the cloud forecast as Nyx last saw it.")
                : String(localized:"Darkness score \(night.score.value) out of 100 (\(night.score.band.label)).")+" "+(night.basisCaption(typical:true) ?? "")
            #expect(night.spokenSummary(.eventNote) == note)
            // On the usual clouds the note's first line has said the clouds, so the reason leaves them out.
            let notes=CalendarDraft(night: night, closure: nil).notes
            #expect(notes.hasPrefix(note+"\n"+TripPlanner.reason(night, clouds: night.basis != .usual)+"."))
            for missing in ["no cloud forecast yet", "cloud forecast unavailable"] { #expect(notes.lowercased().components(separatedBy: missing).count<=2, "\(notes)") }
        }
    }
    /// Siri's answers for tonight and for the best night, full and voice-only.
    @Test func siriSentencesAreUnchanged() throws {
        for night in try fixtures() {
            let park=night.park, score=night.score
            for voiceOnly in [false, true] {
                let body:String
                if night.sky.darkHours==0 { body=String(localized:"No true darkness tonight at \(park.shortName). The darkness score is \(score.value) out of 100.") }
                else if voiceOnly {
                    let basis=score.hasForecast ? "" : " "+(night.basis.isEarlyLook ? String(localized:"An early look at the clouds.") : night.withTypicalClouds(String(localized:"No cloud forecast yet.")))
                    let tonight=String(localized:"Tonight")
                    body=String(localized:"\(tonight) at \(park.shortName): \(score.value), \(score.band.label).")+basis
                }
                else {
                    let caption=night.basisCaption() ?? String(localized:"Includes cloud forecast.")
                    // A place the Park Service does not run ends on `ClosureLine.unknown`, which says to check access itself.
                    body=ClosureLine.unknown(park) == nil ? String(localized:"\(park.shortName): \(score.value) out of 100, \(score.band.label). \(caption) Confirm conditions and park access before traveling.")
                        : String(localized:"\(park.shortName): \(score.value) out of 100, \(score.band.label). \(caption)")
                }
                // One answer on every device (`TonightAnswer`), which the iPhone's intent says.
                #expect(TonightAnswer(night: night).dialog(voiceOnly: voiceOnly) == body)
                #expect(DarknessAnswer.dialog(night, closure: nil, voiceOnly: voiceOnly) == body)
                #expect(DarknessAnswer.dialog(night, closure: "Park closed.", voiceOnly: voiceOnly) == "Closure alert: Park closed. "+body)

                let answer=BestNightSearch.Answer(nights: [night], count: 14)
                let best=bestOracle(answer, voiceOnly: voiceOnly)
                #expect(night.spokenSummary(.siriBest(count: 14, voiceOnly: voiceOnly, noDarkness: answer.noDarkness)) == best)
                #expect(BestNightSearch.dialog(answer, voiceOnly: voiceOnly) == best)
            }
        }
    }
    /// `BestNightSearch.dialog` as it was written inline.
    func bestOracle(_ answer: BestNightSearch.Answer, voiceOnly: Bool) -> String {
        let night=answer.best, park=night.park
        let day=park.programDate(park.isoDay(night.id))
        // With no true darkness in any night searched, the answer opens by saying so, by voice as on
        // screen (round 1, B2: the voice-only answer once skipped it).
        if answer.noDarkness {
            return String(localized:"No true darkness at \(park.shortName) in the next \(answer.count) nights. The best is \(day), \(night.score.value) out of 100.")
        }
        if voiceOnly {
            let basis=night.score.hasForecast ? "" : " "+(night.basis.isEarlyLook ? String(localized:"An early look at the clouds.") : night.withTypicalClouds(String(localized:"No cloud forecast yet.")))
            return String(localized:"\(day) at \(park.shortName): \(night.score.value), \(night.score.band.label).")+basis
        }
        let basis=night.basisCaption(typical:true) ?? String(localized:"Includes cloud forecast.")
        if ClosureLine.unknown(park) != nil { return String(localized:"The best of the next \(answer.count) nights: \(day) at \(park.shortName), \(night.score.value) out of 100, \(night.score.band.label). \(basis)") }
        return String(localized:"The best of the next \(answer.count) nights: \(day) at \(park.shortName), \(night.score.value) out of 100, \(night.score.band.label). \(basis) Confirm conditions and park access before traveling.")
    }

    // MARK: Colours

    @Test func nightLookColoursKeepTheirValues() {
        #expect(NyxPalette.starlightRGB == SIMD3<Double>(0.961,0.945,0.902) && NyxPalette.amberRGB == SIMD3<Double>(1,0.706,0.329))
        #expect(NyxPalette.starlight == Color(red:0.961,green:0.945,blue:0.902) && NyxPalette.amber == Color(red:1,green:0.706,blue:0.329))
        #expect(NightLook.starlight == SIMD3<Double>(0.961,0.945,0.902) && NightLook.amber == SIMD3<Double>(1,0.706,0.329))
        for nightVision in [false, true] {
            for highContrast in [false, true] {
                let palette=NyxPalette(nightVision: nightVision, highContrast: highContrast)
                #expect(palette.ink == (nightVision ? .white : Color(red:0.961,green:0.945,blue:0.902)))
                #expect(palette.accent == (nightVision ? palette.ink : Color(red:1,green:0.706,blue:0.329)))
                // Siri's cards: `LinearGradient(colors:[.black,palette.panel],startPoint:.top,endPoint:.bottom)`.
                #expect(palette.snippetGradient == Gradient(colors:[.black,palette.panel]))
            }
        }
        let day=NightLook(nightVision: false)
        #expect(day.ink == Color(red:0.961,green:0.945,blue:0.902) && day.accent == Color(red:1,green:0.706,blue:0.329))
    }
}
