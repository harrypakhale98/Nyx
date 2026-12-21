import Foundation
import Testing
@testable import Nyx

/// One night reads the same everywhere: the park page, the calendar, the river, the widget, Siri
/// and the share card all take what the score rests on from the same words (`Night.basisLabel`,
/// `noForecastSentence`, `bandWithBasis`, `smokeSentence`).
@MainActor @Suite struct BasisWordingTests {
    let now = Date(timeIntervalSince1970: 1_792_180_800) // 2026-10-16 20:00 UTC

    func night(_ park: Park, daysAhead: Int = 0, forecast: Forecast? = nil, detail: ForecastDetail? = nil, climate: CloudClimate = .shared) -> Night {
        let sky = AstronomyEngine().conditions(for: park, on: park.date(park.currentNight(at: now), addingDays: daysAhead))
        return NightPlanner.night(park: park, sky: sky, forecast: forecast, detail: detail, now: now, climate: climate)
    }
    /// Every surface's words for one night, in one list.
    func surfaces(_ night: Night) -> [String] {
        [night.basisCaption(typical: true) ?? "", night.spokenSummary(.calendar(event: nil)), night.spokenSummary(.river),
         night.widgetSummary(closure: nil), TonightAnswer(night: night).dialog(voiceOnly: false), ShareCard(night: night).summary]
    }

    @Test func missingWithinTheHorizonIsUnavailableEverywhere() throws {
        let tonight = night(try park("jotr"))
        #expect(tonight.basis == .usual && !tonight.beyondForecast)
        #expect(tonight.basisLabel == "Cloud forecast unavailable" && tonight.noForecastSentence == "Cloud forecast unavailable.")
        for words in surfaces(tonight) {
            #expect(words.contains("Cloud forecast unavailable"), "\(words)")
            #expect(!words.contains("No cloud forecast yet"), "\(words)")
        }
        #expect(ShareCard(night: tonight).basis == "Cloud forecast unavailable · usual clouds")
        #expect(tonight.bandWithBasis.hasSuffix(", usual clouds"))
    }
    @Test func beyondTheHorizonIsNotYetEverywhere() throws {
        let later = night(try park("jotr"), daysAhead: 12)
        #expect(later.basis == .usual && later.beyondForecast)
        for words in surfaces(later) {
            #expect(words.contains("No cloud forecast yet"), "\(words)")
            #expect(!words.contains("unavailable"), "\(words)")
        }
        #expect(ShareCard(night: later).basis == "No cloud forecast yet · usual clouds")
    }
    /// Beside the label (a night turned to on the watch), the long caption says what the score uses
    /// without opening with the label's own words again.
    @Test func aCaptionBesideItsLabelSkipsTheOpening() throws {
        let tonight = night(try park("jotr")), bare = night(try park("jotr"), climate: CloudClimate(parks: [:]))
        let caption = try #require(tonight.basisCaption(opening: false))
        #expect(!caption.contains("Cloud forecast unavailable") && caption.hasPrefix("This score uses the usual"))
        #expect(bare.basisCaption(opening: false) == "This score counts the Moon and darkness only.")
        #expect(tonight.basisCaption() == Sentences.join([tonight.noForecastSentence ?? "", caption]))
    }
    /// The score breakdown says what the clouds rest on once: the Clouds part opens with it, and the
    /// note under the parts adds only what the part did not say.
    @Test func theBreakdownSaysTheBasisOnce() throws {
        let jotr = try park("jotr")
        let usual = night(jotr), bare = night(jotr, climate: CloudClimate(parks: [:]))
        let fact = ScoreBreakdownView.cloudFact(usual), note = try #require(ScoreBreakdownView.basisNote(usual))
        #expect(fact.hasPrefix("Cloud forecast unavailable.") && !note.contains("Cloud forecast unavailable") && note.hasPrefix("This score uses the usual"))
        #expect(ScoreBreakdownView.cloudFact(bare).contains("This score counts the Moon and darkness only."))
        #expect(ScoreBreakdownView.basisNote(bare) == "The score will change as a forecast arrives.")
        let detail = ScoreBreakdownView.cloudDetail(usualClouds: false, context: false, noForecast: true)
        #expect(detail == "The hourly forecast averaged over true darkness.")
        // An early look the part gives in full (its forecast and the share counted) has no note at all.
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let early = night(jotr, daysAhead: 6, forecast: Forecast(updated: now, times: hours, clouds: hours.map { _ in 40 }))
        try #require(early.basis.isEarlyLook && early.cloudCover != nil && early.score.cloudUsed != nil)
        #expect(ScoreBreakdownView.basisNote(early) == nil && ScoreBreakdownView.cloudFact(early).hasPrefix("Early look: "))
        #expect(ScoreBreakdownView.basisNote(night(jotr, forecast: Forecast(updated: now, times: hours, clouds: hours.map { _ in 40 }))) == nil)
    }
    /// The Moonlight panel's glance words are left out where they would only repeat a rise or set time.
    @Test func theMoonGlanceNeverRepeatsATime() {
        #expect(ParkDetailView.repeatsMoonTimes(.setsAt(now)) && ParkDetailView.repeatsMoonTimes(.risesAt(now)))
        for moon in [MoonInDarkness.allFree, .allUp, .negligible, .noDarkness, .partial(percentFree: 40)] { #expect(!ParkDetailView.repeatsMoonTimes(moon)) }
    }
    @Test func withoutUsualCloudsTheScoreSaysMoonAndDarknessOnly() throws {
        let bare = night(try park("jotr"), climate: CloudClimate(parks: [:]))
        #expect(bare.usualCloud == nil && bare.score.cloudPoints == nil)
        #expect(bare.bandWithBasis == "\(bare.score.band.label), Moon and darkness only")
        #expect(bare.basisCaption() == "Cloud forecast unavailable. This score counts the Moon and darkness only.")
        #expect(ShareCard(night: bare).basis == "Cloud forecast unavailable · Moon and darkness only")
        #expect(NightLookup.basis(bare).hasPrefix("cloud forecast unavailable; scored on the Moon and darkness only"))
        for words in [bare.bandWithBasis, bare.spokenSummary(.scoreWithBasis), ShareCard(night: bare).basis] { #expect(!words.contains("usual clouds"), "\(words)") }
    }
    /// An early look where the place has no usual clouds counts the forecast as it stands, and no
    /// surface says it was eased toward clouds nobody knows.
    @Test func anEarlyLookWithoutUsualCloudsIsCountedAsItStandsEverywhere() throws {
        let jotr = try park("jotr")
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 80 })
        let bare = night(jotr, daysAhead: 6, forecast: forecast, climate: CloudClimate(parks: [:])), eased = night(jotr, daysAhead: 6, forecast: forecast)
        try #require(bare.basis.isEarlyLook && bare.usualCloud == nil && eased.basis.isEarlyLook && eased.usualCloud != nil)
        func key(_ nights: [Night]) -> String { MarkKey.make(nights, past: false, events: [], ring: nil, chosen: true, differentiate: false).rows.first { $0.mark == .half }?.words ?? "" }
        let words = [bare.basisCaption() ?? "", ScoreBreakdownView.cloudFact(bare), ScoreBreakdownView.cloudDetail(usualClouds: false, context: false),
                     ScoreBreakdownView.cloudDetail(usualClouds: false, context: true), NightLookup.basis(bare), FieldView.basisNote(bare) ?? "",
                     key([bare]), UsualCloudsNote.trip([bare]) ?? ""]
        for line in words {
            #expect(line.contains("as it stands"), "\(line)")
            #expect(!line.contains("eased") && !line.contains(" ease "), "\(line)")
        }
        let fact = ScoreBreakdownView.cloudFact(bare)
        #expect(fact.hasPrefix("Early look: the forecast says 80% cloud, ") && fact.hasSuffix(" days ahead. Nyx counts it as it stands.") && !fact.contains("Counted as"))
        #expect(FieldView.basisNote(bare) == bare.basisCaption())
        // With usual clouds, the words are as before.
        #expect(FieldView.basisNote(eased) == eased.basisCaption() && eased.basisCaption()?.contains("eased toward usual clouds") == true)
        #expect(ScoreBreakdownView.cloudFact(eased).contains("mixes it with the usual clouds") && NightLookup.basis(eased).contains("eased toward usual clouds"))
        #expect(key([eased]) == "Early look · forecast eased toward usual clouds")
        #expect(key([eased, bare]) == "Early look · forecast eased toward usual clouds, or counted as it stands")
        #expect(UsualCloudsNote.trip([eased, bare]) == "Nights marked \"Early look\" ease the forecast toward each park's usual clouds, or count it as it stands where those are not known.")
        // A stay's unmarked early look with no usual clouds leans on none.
        #expect(UsualCloudsNote.trip([night(jotr, daysAhead: 1, forecast: forecast)], unmarked: [bare]) == nil)
        #expect(CloudBasis.forecast.earlyLookCaption(usualClouds: false) == nil && CloudBasis.usual.earlyLookCaption(usualClouds: true) == nil)
    }
    @Test func smokeThatLimitsTheScoreIsSaidEverywhere() throws {
        let jotr = try park("jotr")
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 0 })
        let air = HourlySeries(updated: now, times: hours, values: ["aerosol_optical_depth": hours.map { _ in 0.6 }])
        let smoky = night(jotr, forecast: forecast, detail: ForecastDetail(air: air))
        #expect(smoky.score.limit == .smoke(59) && smoky.smokeLabel == "Heavy smoke or haze")
        #expect(smoky.bandWithBasis == "\(smoky.score.band.label), haze or smoke")
        for words in [smoky.spokenSummary(.river), smoky.spokenSummary(.calendar(event: nil)), smoky.widgetSummary(closure: nil, ahead: true)] {
            #expect(words.contains("Smoke or haze limits this night to 59."), "\(words)")
        }
        for words in [smoky.widgetSummary(closure: nil), TonightAnswer(night: smoky).dialog(voiceOnly: false), TonightAnswer(night: smoky).dialog(voiceOnly: true)] {
            #expect(words.contains("Smoke or haze limits tonight to 59."), "\(words)")
        }
        #expect(smoky.spokenSummary(.scoreWithBasis).hasSuffix("haze or smoke"))
        #expect(ShareCard(night: smoky).basis.hasSuffix("· Heavy smoke or haze"))
        #expect(smoky.spokenRow(closure:nil).contains("Heavy smoke or haze."))
        #expect(WeekAcrossParks.spoken(smoky, isBest: false).contains("Heavy smoke or haze"))
        // A night smoke does not hold down says nothing about smoke.
        let clear = night(jotr, forecast: forecast)
        #expect(clear.smokeLabel == nil && !clear.spokenSummary(.river).contains("Smoke"))
    }
    /// Smoke at the same cap as the sky glow the screens name (Cuyahoga Valley's Bortle 6 at 59, Saguaro's
    /// Bortle 5 at 74) is said wherever smoke is, and Ask Nyx's record gives both reasons, each once. Where
    /// the sky glow holds the night lower still (Gateway Arch), smoke is not a reason and is not given as one.
    @Test(arguments: [("cuva", 0.6, 59, "Heavy smoke or haze"), ("sagu", 0.3, 74, "Haze or smoke")])
    func smokeThatTiesWithSkyGlowIsSaidEverywhere(id: String, aerosol: Double, cap: Int, label: String) throws {
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 0 })
        func detail(_ aerosol: Double) -> ForecastDetail {
            ForecastDetail(air: HourlySeries(updated: now, times: hours, values: ["aerosol_optical_depth": hours.map { _ in aerosol }]))
        }
        let smoky = night(try park(id), forecast: forecast, detail: detail(aerosol)), clean = night(try park(id), forecast: forecast)
        #expect(smoky.score.value == cap && smoky.score.limit == .skyGlow(cap) && smoky.score.smokeTie == cap)
        #expect(clean.score.value == cap && clean.score.limit == .skyGlow(cap) && clean.smokeSentence() == nil)
        #expect(smoky.smokeLabel == label && smoky.bandWithBasis == "\(smoky.score.band.label), haze or smoke")
        for words in [smoky.spokenSummary(.river), smoky.spokenSummary(.calendar(event: nil)), smoky.widgetSummary(closure: nil, ahead: true)] {
            #expect(words.contains("Smoke or haze limits this night to \(cap)."), "\(words)")
        }
        for words in [smoky.widgetSummary(closure: nil), TonightAnswer(night: smoky).dialog(voiceOnly: false), TonightAnswer(night: smoky).dialog(voiceOnly: true)] {
            #expect(words.contains("Smoke or haze limits tonight to \(cap)."), "\(words)")
        }
        #expect(ShareCard(night: smoky).basis.hasSuffix("· \(label)"))
        #expect(smoky.spokenRow(closure: nil).contains("\(label).") && WeekAcrossParks.spoken(smoky, isBest: false).contains(label))
        // Where the named cap is said, smoke follows it once and the number is not said again: the breakdown
        // (its meter still the sky glow's), "I'm going" and its alert, and Ask Nyx's record. The watch and
        // Vision Pro show the same `limitSentence`. The sky glow's sentence stays when the smoke clears.
        let glow = "Sky glow limits this night to \(cap).", both = glow+" So does smoke or haze."
        #expect(smoky.score.limitSentence(tonight: true) == "Sky glow limits tonight to \(cap). So does smoke or haze.")
        #expect(clean.score.limitSentence(tonight: false) == glow)
        #expect(ScoreReadout.limitLine(smoky.score, tonight: false) == both+" The four parts add up to \(smoky.score.partsSum), but that limit comes first.")
        #expect(ScoreReadout.limiting(smoky.score) == .glow)
        let going = GoingNight(parkID: id, night: smoky.id, chosenScore: cap+20, chosenAt: now)
        let summary = GoingCheck.summary(going, night: smoky, alternative: nil)
        #expect(summary.hasSuffix(" when you chose it. "+both), "\(summary)")
        #expect(NightLookup.basis(smoky).hasSuffix("; "+both), "\(NightLookup.basis(smoky))")
        #expect(NightLookup.basis(clean).hasSuffix("; "+glow))
        for words in [summary, NightLookup.basis(smoky)] { #expect(words.ranges(of: "moke or haze").count == 1, "\(words)") }
        // Smoke that is itself the cap named is given once.
        let alone = NightLookup.basis(night(try park("jotr"), forecast: forecast, detail: detail(0.6)))
        #expect(alone.hasSuffix("; Smoke or haze limits this night to 59.") && alone.ranges(of: "moke or haze").count == 1, "\(alone)")
        let city = night(try park("jeff"), forecast: forecast, detail: detail(0.6))
        #expect(city.score.limit == .skyGlow(39) && city.smokeLabel == nil)
        for words in surfaces(city)+[NightLookup.basis(city)] { #expect(!words.localizedStandardContains("smoke"), "\(words)") }
    }
    /// Best nights' footer is the shared note (`UsualCloudsNote.plain`) and says only what its rows show,
    /// in the rows' words (`DarknessScore.withBasis`): usual clouds, the Moon and darkness only, an early
    /// look; nothing with full forecasts. It used to say "Nights past the forecast" of tonight's night
    /// with its forecast unavailable, and "usual clouds and the Moon" of a place with no usual clouds.
    @Test func bestNightsFooterSaysWhatItsRowsRestOn() throws {
        let jotr = try park("jotr")
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 20 })
        let full = night(jotr, forecast: forecast), usual = night(jotr), later = night(jotr, daysAhead: 12), bare = night(jotr, climate: CloudClimate(parks: [:]))
        let eased = night(jotr, daysAhead: 6, forecast: forecast), standing = night(jotr, daysAhead: 6, forecast: forecast, climate: CloudClimate(parks: [:]))
        try #require(full.basis == .forecast && usual.basis == .usual && usual.score.cloudPoints != nil && bare.score.cloudPoints == nil)
        try #require(!usual.beyondForecast && later.basis == .usual && later.beyondForecast)
        try #require(eased.basis.isEarlyLook && eased.usualCloud != nil && standing.basis.isEarlyLook && standing.usualCloud == nil)
        #expect(UsualCloudsNote.plain([full]) == nil)
        // Tonight with its forecast missing is not "past the forecast": no "check again as they come closer".
        #expect(UsualCloudsNote.plain([full, usual]) == "Cloud forecast unavailable. Usual clouds count instead.")
        #expect(UsualCloudsNote.plain([full, later]) == "No cloud forecast yet. Usual clouds count instead. Check again as the nights come closer.")
        #expect(UsualCloudsNote.plain([bare]) == "Cloud forecast unavailable. Only the Moon and darkness count.")
        #expect(UsualCloudsNote.plain([usual, later, bare])
                == "No cloud forecast yet, or unavailable. Usual clouds count instead, or only the Moon and darkness where those cannot be used. Check again as the nights come closer.")
        let early = try #require(UsualCloudsNote.plain([full, eased]))
        #expect(early == "An early look eases the forecast toward each place's usual clouds.", "\(early)")
        let asItStands = try #require(UsualCloudsNote.plain([standing]))
        #expect(asItStands.contains("as it stands") && !asItStands.contains("eases"), "\(asItStands)")
        // Both kinds of row: both sentences, the usual clouds first.
        let both = try #require(UsualCloudsNote.plain([later, eased]))
        #expect(both.hasPrefix("No cloud forecast yet. Usual clouds count instead.") && both.hasSuffix("each place's usual clouds."), "\(both)")
        // One sentence for what those nights count, under every list: Tonight's "Estimate" rows and Plan's.
        for nights in [[usual], [later], [bare], [usual, bare], [later, bare]] {
            let note = try #require(UsualCloudsNote(nights))
            #expect(note.estimate.hasSuffix(note.counts) && note.plain.contains(note.counts), "\(nights.count)")
        }
    }
    /// A trip's stay says one word under its score at every text size: the band, "Early look", or "Usual
    /// clouds" (the band alone with no clouds counted). At accessibility sizes it once said "Estimate",
    /// which the stays' note never explains.
    @Test func aStaySaysOneBasisWordAtEverySize() throws {
        let jotr = try park("jotr")
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 20 })
        let full = night(jotr, forecast: forecast), usual = night(jotr), bare = night(jotr, climate: CloudClimate(parks: [:])), early = night(jotr, daysAhead: 6, forecast: forecast)
        #expect(TripStayRow.basisWord(full) == full.score.band.label)
        #expect(TripStayRow.basisWord(early) == "Early look")
        #expect(TripStayRow.basisWord(usual) == "Usual clouds")
        #expect(TripStayRow.basisWord(bare) == bare.score.band.label)
        for night in [full, usual, bare, early] { #expect(TripStayRow.basisWord(night) != "Estimate") }
    }
    /// The week's legend (Tonight's grid and the watch) names every reason a mark in it is hollow: a night
    /// that counts no clouds is never said to rest on usual clouds, in the night's own words, and a week
    /// without one does not mention it. The ring is named only where one is drawn.
    @Test func theWeekLegendExplainsItsHollowNights() throws {
        let jotr = try park("jotr")
        let usual = (0..<7).map { night(jotr, daysAhead: $0) }, bare = night(jotr, daysAhead: 3, climate: CloudClimate(parks: [:]))
        try #require(usual.allSatisfy { $0.basis.fill == .hollow && $0.score.cloudPoints != nil } && bare.basis.fill == .hollow && bare.score.cloudPoints == nil)
        let words = try #require(bare.standaloneBasisLabel).lowercased()
        for ringed in [true, false] {
            let plain = NightMark.weekLegend(usual, ringed: ringed), mixed = NightMark.weekLegend(usual + [bare], ringed: ringed)
            #expect(plain.contains("Hollow: usual clouds.") && !plain.lowercased().contains(words), "\(plain)")
            #expect(mixed.contains("Hollow: usual clouds, or the ") && mixed.lowercased().contains(words), "\(mixed)")
            for legend in [plain, mixed] {
                #expect(legend.contains("The ring marks") == ringed, "\(legend)")
                // Only the marks the week draws: no night here is solid or half-filled.
                #expect(!legend.contains("Solid") && !legend.contains("Half-filled"), "\(legend)")
            }
            #expect(NightMark.weekLegend([bare], ringed: ringed).hasPrefix("Hollow: the Moon and darkness only."))
        }
        // Tonight's grid reads every row it draws, not only the first, and always rings its best night.
        let other = try park("arch")
        let week = WeekAcrossParks.make([usual, (0..<7).map { night(other, daysAhead: $0, climate: CloudClimate(parks: [:])) }])
        #expect(week.rows.count == 2 && week.best != nil)
        #expect(week.legend == NightMark.weekLegend(usual + [bare], ringed: true))
    }
    /// Field mode says what its clouds rest on as the park page does, naming the place and the new moon
    /// the usual clouds are read at, never "the park's usual clouds" for any place at all.
    @Test func fieldModeNamesThePlaceItsUsualCloudsAreFor() throws {
        let jotr = try park("jotr")
        let usual = night(jotr)
        let note = try #require(FieldView.basisNote(usual))
        #expect(note == usual.basisCaption() && note.contains(jotr.shortName) && note.hasPrefix("Cloud forecast unavailable."), "\(note)")
        #expect(!note.contains("the park's usual clouds"))
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        #expect(FieldView.basisNote(night(jotr, forecast: Forecast(updated: now, times: hours, clouds: hours.map { _ in 20 }))) == nil)
    }
}
