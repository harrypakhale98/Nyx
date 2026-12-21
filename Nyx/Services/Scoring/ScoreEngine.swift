import Foundation

nonisolated protocol ScoreProviding: Sendable {
    func score(sky: SkyConditions, bortle: Int, cloud: Double?, basis: CloudBasis, aerosol: Double?) -> DarknessScore
}
extension ScoreProviding {
    /// A night scored with `cloudCover` as a forecast (nil: no cloud figure at all), no smoke cap.
    nonisolated func score(sky: SkyConditions, bortle: Int, cloudCover: Double?) -> DarknessScore {
        score(sky: sky, bortle: bortle, cloud: cloudCover, basis: cloudCover == nil ? .usual : .forecast, aerosol: nil)
    }
}
nonisolated struct ScoreEngine: ScoreProviding {
    /// The scoring rules' version: bump it with any change here (or in what the score reads: the
    /// astronomy, the cloud basis, the caps) that can move a score. Apple Watch compares it, with the
    /// bundled parks and usual clouds (`WatchContext.bundledData`), and says when its Nyx and the
    /// iPhone's would score the same night differently.
    static let rulesVersion = 5
    /// Four parts are added, then the weakest link caps the sum.
    ///
    /// **Parts**: 40 moon + 25 clouds + 20 Bortle + 15 duration.
    /// - Moon: 40 × (1 − moonlight), where moonlight is the Krisciunas–Schaefer moonlight over
    ///   true darkness (`SkyConditions.moonlight`, 0 with no Moon, 1 for a full Moon high all
    ///   through it). With no true darkness there is no horizon credit: 40 × (1 − illumination).
    /// - Clouds: 25 × (1 − cloud%), where the cloud is the forecast (counted whole up to about three
    ///   days ahead), the place's usual clouds for the month, or a blend by lead time (`CloudBasis`).
    ///   With no cloud figure at all the other parts are scaled by 1/0.75 and the night says "Moon
    ///   and darkness only": a place with no usual clouds on record (every national park has its own;
    ///   the world grid has none at sea, so some island and marine places lack them) once its forecast
    ///   no longer counts, and a summit above the clouds (`Park.aboveInversion`, Haleakalā) past its
    ///   seven days of cloud layers. Such a night is ranked after every night that counts clouds
    ///   (`NightPlanner.better`).
    /// - Bortle: 20 × (9 − B)/8. Duration: 15 × min(1, dark hours / 10).
    ///
    /// **Caps** (the score is the lowest of the sum and each cap; `DarknessScore.limit` names the
    /// one that binds, so the breakdown can say it in plain words; on a tie, the first of darkness,
    /// moonlight, sky glow, clouds, smoke, and `DarknessScore.smokeTie` keeps that smoke holds the
    /// night there too, so smoke that limits a night is always said):
    /// - Darkness: no true darkness caps at 39 (Poor), lifting smoothly over the first three hours.
    /// - Moonlight: 100 − 61 × moonlight^(2/3), the same moonlight the Moon's points use. No Moon
    ///   caps nothing; a full Moon high through the dark hours brightens the sky about as much as a
    ///   Bortle 7 town and caps near 39, as the sky-glow cap does there; a first-quarter Moon up for
    ///   the evening keeps a night out of Pristine. Rules version 2 (2026-10-20); before it a full
    ///   Moon at a dark park could read Good. Version 2 also eases each place's usual clouds from one
    ///   month's middle to the next (`CloudClimate.typical`). Version 3 (2026-10-31): Denali's and
    ///   Kenai Fjords' usual clouds are their forecast site's, not the park centre's. Version 4
    ///   (2026-11-01): a night reads its usual cloud at the nearest new Moon (`NightPlanner.usual`),
    ///   so the clouds cap is the same across one new Moon's nights. Version 5 (2026-12-15): a night
    ///   called a forecast counts the forecast whole (`CloudBasis.forecastWeight` is 1 up to 3.35 days
    ///   ahead, where it had been 0.95 to 1). Only nights 3.0 to 3.35 days ahead move: by at most 1
    ///   through the clouds' points, and where the clouds cap binds by 0.045 × the gap between the
    ///   forecast and the usual clouds, at most 4 (forecast 83%, usual 11%: 29 became 25). On a tie
    ///   the sky-glow cap is named before clouds and smoke (no score moves for that).
    /// - Clouds: 100 − 0.9 × cloud% (overcast 10, 80% 28, 50% 55, 30% 73, 10% 91). Additive clouds
    ///   alone could never pull a moonless desert night below Good; a cap can.
    /// - Sky glow: Bortle 1–2 100, 3 89, 4 84, 5 74, 6 59, 7 and above 39. "Pristine" needs a
    ///   Bortle 2 sky or darker.
    /// - Smoke: aerosol optical depth 0.25–0.5 caps at 74 (Good at most), 0.5 and above at 59
    ///   (Fair at most). Unknown aerosol caps nothing.
    func score(sky: SkyConditions, bortle: Int, cloud cloudCover: Double?, basis: CloudBasis, aerosol: Double?) -> DarknessScore {
        let light = sky.scoredMoonlight
        let moon = 40 * (1-min(1,max(0,light)))
        let cloud = cloudCover.flatMap { $0.isFinite ? min(100,max(0,$0)) : nil }
        let cloudPoints = cloud.map { 25*(1-$0/100) }
        let glow = 20 * Double(9-min(9,max(1,bortle)))/8
        let length = 15 * min(1,max(0,sky.darkHours)/10)
        let divisor = cloudPoints == nil ? 0.75 : 1.0
        let sum = max(0, Int(((moon+(cloudPoints ?? 0)+glow+length)/divisor).rounded()))
        // In order of precedence on a tie (`min(by:)` keeps the first): what never changes for the
        // night first, so the named cap stays put when a forecast arrives or smoke clears. The darkness
        // and the Moon are fixed by the sky, sky glow by the place; then the clouds, then smoke.
        let smoke = aerosol.flatMap(Self.smokeCap)
        let caps: [ScoreLimit] = [.darkness(Self.cap(darkHours: sky.darkHours)), .moonlight(Self.moonCap(light)), .skyGlow(Self.glowCap(bortle: bortle)),
                                  cloud.map { .clouds(Self.cloudCap($0)) }, smoke.map { .smoke($0) }].compactMap { $0 }
        let binding = caps.filter { $0.cap<sum }.min { $0.cap<$1.cap }
        // Smoke at the same cap as the one named: no score moves, but both hold the night down.
        let tie = binding.flatMap { named in smoke.flatMap { $0 == named.cap && named != .smoke($0) ? $0 : nil } }
        return DarknessScore(value: binding?.cap ?? sum, moonPoints: moon/divisor, cloudPoints: cloudPoints,
                             bortlePoints: glow/divisor, lengthPoints: length/divisor, basis: cloud == nil ? .usual : basis, cloudUsed: cloud, limit: binding, smokeTie: tie)
    }
    /// The highest score a night can reach given its hours of true darkness.
    static func cap(darkHours: Double) -> Int {
        guard darkHours.isFinite, darkHours>0 else { return 39 }
        return min(100, Int((39 + 61*darkHours/3).rounded(.down)))
    }
    /// The highest score a night's moonlight allows (0 no Moon, 1 a full Moon at the zenith all night).
    static func moonCap(_ moonlight: Double) -> Int {
        guard moonlight.isFinite else { return 100 }
        return Int((100 - 61*pow(min(1, max(0, moonlight)), 2.0/3)).rounded())
    }
    /// The highest score a night can reach under `cloud` percent cover.
    static func cloudCap(_ cloud: Double) -> Int { Int((100-0.9*min(100,max(0,cloud))).rounded()) }
    /// The highest score a park's sky glow allows, by its Bortle class.
    static func glowCap(bortle: Int) -> Int {
        switch bortle { case ...2: 100; case 3: 89; case 4: 84; case 5: 74; case 6: 59; default: 39 }
    }
    /// The highest score smoke or haze allows; nil below an aerosol optical depth of 0.25.
    static func smokeCap(_ aerosol: Double) -> Int? {
        guard aerosol.isFinite else { return nil }
        return aerosol>=0.5 ? 59 : aerosol>=0.25 ? 74 : nil
    }
}
