import Foundation
import Testing
@testable import Nyx

/// Rules version 5 (2026-12-15, DECISIONS "A forecast night counts the forecast whole; sky glow named
/// first on a tie"): a night labelled a forecast counts the forecast whole, so the clouds the breakdown
/// shows are the clouds its score and its cap used; and on a tie between caps, sky glow is named
/// before clouds and smoke, since it never changes.
@MainActor struct RulesV5Tests {
    let scoring = ScoreEngine()
    /// A clear, moonless 12-hour night whose times are whole seconds, so a forecast issued a whole
    /// number of seconds before the middle of its cloud window has exactly the lead asked for.
    func sky() -> SkyConditions {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return SkyConditions(evening: start, end: start.addingTimeInterval(86400), sunset: start.addingTimeInterval(6*3600), sunrise: start.addingTimeInterval(22*3600),
                             civilDusk: nil, nauticalDusk: nil, darkStart: start.addingTimeInterval(8*3600), darkEnd: start.addingTimeInterval(20*3600),
                             state: .normal, moon: MoonPhase(fraction: 0), moonrise: nil, moonset: nil, moonBelowFraction: 1, darkHours: 12, moonlight: 0)
    }
    func forecast(updated: Date, cover: Double) -> Forecast {
        let first = (floor(updated.timeIntervalSince1970/3600)-24)*3600
        let hours = (0..<(17*24)).map { first+Double($0)*3600 }
        return Forecast(updated: updated, times: hours, clouds: hours.map { _ in cover })
    }

    /// The label and the clouds agree on both sides of where a forecast stops counting in full: at
    /// 3.0, 3.2 and 3.35 days ahead a night is a forecast and counts the forecast's 90% whole (before
    /// version 5 it mixed in up to 5% usual clouds while saying "forecast"); at 3.4 days it is an
    /// early look eased toward the usual clouds. The immersive sky (`SkyDome.cloud`) draws the clouds scored.
    @Test func aForecastNightCountsTheForecastWhole() throws {
        let deva = try park("deva"), sky = sky()
        let window = sky.cloudWindow
        let middle = window.start.addingTimeInterval(window.end.timeIntervalSince(window.start)/2)
        let usual = try #require(NightPlanner.usual(deva, on: sky.evening, climate: .shared)?.cloud)
        #expect(abs(usual-90) > 20, "the usual clouds must differ from the forecast for the mix to show")
        for lead in [3.0, 3.2, 3.35, 3.4] {
            let cloudy = forecast(updated: middle.addingTimeInterval(-lead*86400), cover: 90)
            let night = NightPlanner.night(park: deva, sky: sky, forecast: cloudy, detail: nil, now: middle)
            let drawn = try #require(SkyDome.cloud(at: middle, forecast: cloudy, basis: night.basis, usual: night.usualCloud, reference: middle), "\(lead)")
            let used = try #require(night.score.cloudUsed, "\(lead)")
            if lead < 3.4 {
                #expect(night.basis == .forecast, "\(lead) days ahead is a forecast")
                #expect(used == 90 && night.cloudCover == 90 && drawn == 0.9, "\(lead) days ahead counts the forecast whole: used \(used), drawn \(drawn)")
                #expect(night.score.limit == .clouds(ScoreEngine.cloudCap(90)), "\(lead)")
            } else {
                let weight = (10-lead)/7
                #expect(night.basis == .blended(weight: weight, leadDays: lead), "\(lead) days ahead is an early look")
                #expect(abs(used-(weight*90+(1-weight)*usual)) < 1e-9 && abs(drawn-used/100) < 1e-9, "\(lead)")
            }
        }
    }
    /// The weight itself: 1 wherever the label would be a forecast, never a value between 0.95 and 1.
    @Test func forecastWeightSnapsToWholeWhereTheLabelIsForecast() {
        #expect(CloudBasis.forecastWeight(leadDays: 3.35) == 1 && CloudBasis.forecastWeight(leadDays: 3.2) == 1)
        #expect(abs(CloudBasis.forecastWeight(leadDays: 3.4)-6.6/7) < 1e-12)
        for step in 0...200 {
            let lead = 2.5+Double(step)*0.01
            let weight = CloudBasis.forecastWeight(leadDays: lead)
            #expect(weight == 1 || weight < 0.95, "\(lead): \(weight)")
            #expect((CloudBasis.from(weight: weight, leadDays: lead) == .forecast) == (weight == 1), "\(lead)")
        }
    }

    // MARK: Which cap is named on a tie

    /// A Bortle 5 park (sky glow caps at 74) under 29% cloud (the clouds cap rounds to 74) and smoke of
    /// optical depth 0.3 (74): the score is 74 whichever is named, and sky glow is named, because it is
    /// the one that never changes. Clouds still come before smoke, and darkness and the Moon before both.
    @Test func skyGlowIsNamedFirstOnATie() {
        let clear = sky()
        #expect(ScoreEngine.cloudCap(29) == 74 && ScoreEngine.glowCap(bortle: 5) == 74 && ScoreEngine.smokeCap(0.3) == 74)
        let cloudTie = scoring.score(sky: clear, bortle: 5, cloud: 29, basis: .forecast, aerosol: nil)
        #expect(cloudTie.value == 74 && cloudTie.limit == .skyGlow(74))
        let smokeTie = scoring.score(sky: clear, bortle: 5, cloud: 0, basis: .forecast, aerosol: 0.3)
        #expect(smokeTie.value == 74 && smokeTie.limit == .skyGlow(74))
        let threeWay = scoring.score(sky: clear, bortle: 5, cloud: 29, basis: .forecast, aerosol: 0.3)
        #expect(threeWay.value == 74 && threeWay.limit == .skyGlow(74))
        // Clouds and smoke both at 59 under a dark sky: clouds, as before.
        #expect(ScoreEngine.cloudCap(45.5) == 59 && ScoreEngine.smokeCap(0.6) == 59)
        let cloudsAndSmoke = scoring.score(sky: clear, bortle: 2, cloud: 45.5, basis: .forecast, aerosol: 0.6)
        #expect(cloudsAndSmoke.value == 59 && cloudsAndSmoke.limit == .clouds(59))
        // No true darkness ties every cap at 39 in a Bortle 7 town: the darkness is named.
        let dark = SkyConditions(evening: clear.evening, end: clear.end, sunset: clear.sunset, sunrise: clear.sunrise, civilDusk: nil, nauticalDusk: nil,
                                 darkStart: nil, darkEnd: nil, state: .noAstronomicalDarkness, moon: MoonPhase(fraction: 0), moonrise: nil, moonset: nil,
                                 moonBelowFraction: 1, darkHours: 0, moonlight: 0)
        let town = scoring.score(sky: dark, bortle: 7, cloud: 0, basis: .forecast, aerosol: nil)
        #expect(town.value == 39 && town.limit == .darkness(39))
    }
    /// The rules' version moved to 5 with these two changes, so the watch's parity check and Hindsight
    /// treat a night scored by version 4 as scored by other rules.
    @Test func rulesVersionIsFive() {
        #expect(ScoreEngine.rulesVersion == 5)
    }
}
