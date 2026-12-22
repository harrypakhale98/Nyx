import Foundation
import simd

/// A meteor shower's radiant on one park's night, the point its meteors seem to come from, for the Vision Pro
/// immersive sky and the window's written one. It stands at the place `SkyAlmanac.showers` works the rate out
/// from. The iPhone app compiles it so its tests can check it, as with `SkyDome`.
nonisolated struct ShowerRadiant: Sendable, Equatable {
    let shower: SkyAlmanac.ShowerNight
    /// Among the stars, in radians: the published radiant moved on by its drift to this night.
    let ra: Double, dec: Double

    /// The radiant worth marking on a night: What's up's shower, when it is the peak's own night or brings five an
    /// hour, the iPhone's rule for its panorama (`HorizonSky`). Nil too where no moment of true darkness has the
    /// radiant up, so nothing is marked in a sky where no meteor is expected.
    init?(_ night: SkyAlmanac.ShowerNight?, sky: SkyConditions) {
        guard let night, night.best != nil, night.hourlyRate >= 5 || night.isPeakNight else { return nil }
        shower = night
        let middle = sky.evening.addingTimeInterval(12*3600)
        (ra, dec) = night.shower.radiant(daysAfterPeak: middle.timeIntervalSince(night.peak)/86400)
    }
    /// "Geminids radiant", as the iPhone's panorama names it.
    var name: String { String(localized: "\(shower.shower.localizedName) radiant", comment: "The point in the sky a meteor shower's meteors seem to come from, named for the shower: \"Geminids radiant\".") }
    /// Altitude and azimuth at a moment, in degrees.
    func place(at date: Date, park: Park) -> (altitude: Double, azimuth: Double) {
        let h = AstronomyEngine().horizontal(date: date, park: park, ra: ra, dec: dec)
        return (h.altitude, h.azimuth)
    }
    /// What the rate and the best moment are, said beside the radiant's place in the sky: "from 60 to 130 meteors an
    /// hour", "Best around 2:10 a.m., Moon down.". The rate is the best moment's, so the two go together; a park that
    /// closes to the public every night has no moment to name, as everywhere (`ShowerPlan.Row.best`).
    func words(spoken: Bool, sky: SkyConditions, park: Park) -> [String] {
        let best = park.closesAtNight ? nil : WhatsUp.bestMoment(shower, sky: sky, park: park)
        return [spoken ? ShowerPlan.spokenRate(shower.hourlyRate) : WhatsUp.rateText(shower.hourlyRate)]+(best.map { [$0] } ?? [])
    }
    /// How many an hour the sky draws with the radiant at `altitude`: the best moment's rate, less as the radiant
    /// stands lower, by the rate's own sine (`SkyAlmanac.showers`), none once it has set. Drawn only, never said.
    func drawnRate(altitude: Double) -> Double {
        guard altitude > 0 else { return 0 }
        let best = max(0.01, sin(shower.radiantAltitude*SkyAlmanac.rad))
        return Double(shower.hourlyRate)*min(1, sin(altitude*SkyAlmanac.rad)/best)
    }
}

/// When and where the immersive sky's meteors fall.
///
/// **The rate** is the shower's own, told ten times faster: an hour of meteors in six minutes, which the sky says at
/// your feet (`note`, Vision Pro's own words). The Geminids at their best in a dark park, about 130 an hour, bring one every three
/// seconds over the whole sky, half of them behind you; a shower of 20 an hour, one every eighteen seconds. Slower
/// than the iPhone's small picture of a shower, since here they fall all around. The rate is a trained observer's
/// ceiling, as every rate Nyx gives; it is never raised to fill the sky.
///
/// **The flight** is not sped up: under a second, a streak 7 to 15° long. Each runs on the great circle through the radiant, away
/// from it, longer the farther off it begins, as real ones do; and all are above the horizon, as the rate counts them.
///
/// Seeded, so a park's night falls the same way each time, and unevenly within each interval, as real ones do.
nonisolated struct MeteorSky: Sendable, Equatable {
    /// How many times faster than the real sky.
    static let pace = 10.0
    /// How much of the shower a still sky holds, drawn at once: under Reduce Motion or with flashing lights dimmed.
    static let stillMinutes = 10
    /// Seconds one is seen for.
    static let flight = 0.9
    /// None is drawn lower than this, in degrees, where the land and the haze are.
    static let floor = 8.0
    /// The share of a flight in which the head runs its whole path; the tail follows as far behind.
    private static let run = 0.65
    let seed: String
    /// Meteors an hour at this moment (`ShowerRadiant.drawnRate`).
    let rate: Double

    /// A streak from `tail` to `head`, unit vectors in the sky's world frame.
    struct Streak: Sendable, Equatable { let tail: SIMD3<Double>, head: SIMD3<Double> }
    struct Meteor: Sendable, Equatable {
        /// Seconds on the drawn clock.
        let begins: Double
        /// Its whole path, away from the radiant.
        let path: Streak
        /// How bright, 0.5 to 1: most are faint.
        let light: Double
        /// The streak at `progress` through its flight, 0 to 1: it draws out of its first point, and closes on its last.
        func streak(at progress: Double) -> Streak {
            let head = min(1, max(0, progress)/MeteorSky.run), tail = max(0, (min(1, progress)-(1-MeteorSky.run))/MeteorSky.run)
            return Streak(tail: MeteorSky.between(path.tail, path.head, tail), head: MeteorSky.between(path.tail, path.head, head))
        }
    }
    /// Seconds on screen between one meteor and the next, on average; nil when fewer than one an hour falls.
    var interval: Double? { rate >= 1 ? 3600/Self.pace/rate : nil }
    /// The one meteor of interval `n`; nil where no heading tried stays above the horizon.
    func meteor(_ n: Int, from radiant: SIMD3<Double>) -> Meteor? {
        guard let interval else { return nil }
        let begins = (Double(n)+chance(n, 0))*interval, light = 0.5+0.5*pow(chance(n, 1), 2)
        // Two directions across the radiant's own.
        let r = simd_normalize(radiant), aside: SIMD3<Double> = abs(r.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let u = simd_normalize(simd_cross(aside, r)), v = simd_cross(r, u), low = sin(Self.floor*Double.pi/180)
        for attempt in 0..<24 {
            let heading = chance(n, 2+2*attempt)*2*Double.pi, off = (12+68*chance(n, 3+2*attempt))*Double.pi/180
            let across = u*cos(heading)+v*sin(heading), length = (5+10*sin(off))*Double.pi/180
            let path = Streak(tail: r*cos(off)+across*sin(off), head: r*cos(off+length)+across*sin(off+length))
            if path.tail.y > low, path.head.y > low { return Meteor(begins: begins, path: path, light: light) }
        }
        return nil
    }
    /// Those in flight at `time`, each with how far along it is (0 to 1).
    func falling(at time: Double, from radiant: SIMD3<Double>) -> [(id: Int, meteor: Meteor, progress: Double)] {
        guard let interval else { return [] }
        let last = Int((time/interval).rounded(.down)), first = Int(((time-Self.flight)/interval).rounded(.down))
        return (first...last).compactMap { n in
            guard let meteor = meteor(n, from: radiant) else { return nil }
            let progress = (time-meteor.begins)/Self.flight
            return progress >= 0 && progress < 1 ? (n, meteor, progress) : nil
        }
    }
    /// `stillMinutes` of them, drawn whole.
    func still(from radiant: SIMD3<Double>) -> [Meteor] {
        guard rate >= 1 else { return [] }
        return (0..<Int((rate*Double(Self.stillMinutes)/60).rounded())).compactMap { meteor($0, from: radiant) }
    }

    /// The point `t` of the way from `a` to `b` on the great circle through them.
    fileprivate static func between(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> {
        let angle = acos(max(-1, min(1, simd_dot(a, b))))
        guard angle > 1e-9 else { return a }
        return (a*sin((1-t)*angle)+b*sin(t*angle))/sin(angle)
    }
    /// A number from 0 up to 1 for draw `k` of meteor `n`, the same each time (SplitMix64 over the seed's FNV-1a hash).
    private func chance(_ n: Int, _ k: Int) -> Double {
        var x: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 { x = (x ^ UInt64(byte)) &* 0x100000001b3 }
        x = x &+ (UInt64(bitPattern: Int64(n)) &* 0x9e3779b97f4a7c15) &+ (UInt64(k) &* 0xd1b54a32d192ed03)
        x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return Double((x ^ (x >> 31)) >> 11)/Double(UInt64(1)<<53)
    }
}
