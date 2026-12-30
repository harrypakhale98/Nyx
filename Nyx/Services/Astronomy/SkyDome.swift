import Foundation
import simd

/// The geometry of standing under a park's sky, for the Vision Pro immersive space: where a body
/// at an altitude and azimuth sits around the viewer, how the whole celestial sphere turns for a
/// moment (so the stars are built once and only a rotation changes while the night is scrubbed),
/// how a scrub position maps to a time, and how bright twilight leaves the sky.
/// Shared with the iPhone app only so its tests can check it against `AstronomyEngine`.
///
/// World frame (RealityKit): x to the viewer's right, y up, −z ahead. Ahead is the `facing`
/// azimuth, not the real north: the immersive sky is not aligned to the room.
nonisolated enum SkyDome {
    private static let rad = Double.pi/180

    /// South ahead in the northern hemisphere, north in the southern: the Milky Way's core, the
    /// Moon and the planets cross that half of the sky, so the view opens on what moves.
    static func facing(for park: Park) -> Double { park.latitude < 0 ? 0 : 180 }

    /// Unit direction in the world frame for an altitude and azimuth (degrees, azimuth from north
    /// through east), with `facing` straight ahead.
    static func direction(altitude: Double, azimuth: Double, facing: Double) -> SIMD3<Double> {
        let alt = altitude*rad, d = (azimuth-facing)*rad
        return SIMD3(cos(alt)*sin(d), sin(alt), -cos(alt)*cos(d))
    }
    /// Altitude and azimuth (degrees) of a world direction: the inverse of `direction`.
    static func horizontal(of v: SIMD3<Double>, facing: Double) -> (altitude: Double, azimuth: Double) {
        let n = simd_normalize(v)
        let az = atan2(n.x, -n.z)/rad + facing
        return (asin(max(-1, min(1, n.y)))/rad, az - floor(az/360)*360)
    }
    /// Celestial unit vector: x toward RA 0 on the equator, z toward the north celestial pole.
    static func celestial(ra: Double, dec: Double) -> SIMD3<Double> {
        SIMD3(cos(dec)*cos(ra), cos(dec)*sin(ra), sin(dec))
    }
    /// Local mean sidereal time (radians), the same expression `AstronomyEngine` uses.
    static func localSiderealTime(_ date: Date, longitude: Double) -> Double {
        let jd = date.timeIntervalSince1970/86400 + 2440587.5
        let t = (jd-2451545)/36525
        let degrees = 280.46061837 + 360.98564736629*(jd-2451545) + 0.000387933*t*t - t*t*t/38710000 + longitude
        return (degrees - floor(degrees/360)*360)*rad
    }
    /// The rotation that carries celestial vectors into the world frame at a moment: turn the
    /// sphere by sidereal time, tip it by the park's latitude, then face `facing`. A proper
    /// rotation (determinant 1), so it can drive an entity's orientation.
    static func rotation(at date: Date, latitude: Double, longitude: Double, facing: Double) -> simd_double3x3 {
        let lst = localSiderealTime(date, longitude: longitude)
        let spin = simd_double3x3(rows: [SIMD3(cos(lst), sin(lst), 0), SIMD3(-sin(lst), cos(lst), 0), SIMD3(0, 0, 1)])
        let phi = latitude*rad
        // East, north, up from the turned celestial frame.
        let local = simd_double3x3(rows: [SIMD3(0, 1, 0), SIMD3(-sin(phi), 0, cos(phi)), SIMD3(cos(phi), 0, sin(phi))])
        let f = facing*rad
        let world = simd_double3x3(rows: [SIMD3(cos(f), -sin(f), 0), SIMD3(0, 0, 1), SIMD3(-sin(f), -cos(f), 0)])
        return world*local*spin
    }
    static func rotation(at date: Date, park: Park) -> simd_double3x3 {
        rotation(at: date, latitude: park.latitude, longitude: park.longitude, facing: facing(for: park))
    }
    /// Galactic to equatorial (J2000, radians), from the north galactic pole (RA 192.859°, Dec +27.128°).
    static func equatorial(galacticLongitude l: Double, latitude b: Double) -> (ra: Double, dec: Double) {
        let poleRA = 192.85948*rad, poleDec = 27.12825*rad, node = 122.93192*rad
        let dec = asin(max(-1, min(1, sin(b)*sin(poleDec) + cos(b)*cos(poleDec)*cos(node-l))))
        let ra = poleRA + atan2(cos(b)*sin(node-l), sin(b)*cos(poleDec) - cos(b)*sin(poleDec)*cos(node-l))
        return (ra - floor(ra/(2*Double.pi))*2*Double.pi, dec)
    }

    // MARK: Scrubbing a night

    /// The stretch a night's sky can be moved through, on the iPhone's slider and Vision Pro's: sunset to sunrise.
    /// Under the polar night, 4 pm to 8 am park time, so its twilight is there to see as on any other night (what
    /// is worth looking for is still searched in true darkness alone, `SkyAlmanac.nightWindow`), and longer in the far
    /// north, where true darkness itself runs past those hours; under the midnight sun,
    /// the four hours around the Sun's lowest point that the rest of the app uses.
    static func span(for sky: SkyConditions) -> DateInterval {
        if let sunset = sky.sunset, let sunrise = sky.sunrise, sunrise > sunset { return DateInterval(start: sunset, end: sunrise) }
        if sky.state == .polarNight {
            let four = sky.evening.addingTimeInterval(4*3600), eight = sky.evening.addingTimeInterval(20*3600)
            return DateInterval(start: min(four, sky.darkStart ?? four), end: max(eight, sky.darkEnd ?? eight))
        }
        let window = sky.cloudWindow
        return DateInterval(start: window.start, end: max(window.start, window.end))
    }
    /// The moment at a scrub position (0 at the start of the span, 1 at its end; clamped).
    static func moment(_ fraction: Double, in span: DateInterval) -> Date {
        let f = fraction.isFinite ? min(1, max(0, fraction)) : 0
        return span.start.addingTimeInterval(span.duration*f)
    }
    /// The scrub position of a moment: the inverse of `moment`.
    static func fraction(of date: Date, in span: DateInterval) -> Double {
        guard span.duration > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(span.start)/span.duration))
    }
    /// The scrub position a drag across the immersive sky asks for: the sky turned with the hand
    /// by `degrees` of azimuth at its own 15.04° an hour. Westward (to the right, facing south)
    /// moves time forward in the northern sky; facing north from the southern hemisphere, west is
    /// to the left, so the sign turns over. Clamped to the night.
    static func dragTarget(from start: Double, degrees: Double, southern: Bool, span: DateInterval) -> Double {
        guard span.duration > 0, degrees.isFinite else { return start }
        let hours = degrees/15.04*(southern ? -1 : 1)
        return min(1, max(0, start+hours*3600/span.duration))
    }
    /// One step of following a drag: a quick ease toward the goal, but never more than `limit`
    /// degrees of sky a second, however fast the hand moves. `degreesPerNight` is how far the sky
    /// turns from scrub position 0 to 1.
    static func chaseStep(from current: Double, toward goal: Double, seconds: Double, degreesPerNight: Double, limit: Double) -> Double {
        guard degreesPerNight > 0 else { return goal }
        guard seconds > 0 else { return current }
        let gap = goal-current
        guard abs(gap) >= 0.0001 else { return goal }
        let cap = limit*seconds/degreesPerNight
        return current+max(-cap, min(cap, gap*min(1, seconds*14)))
    }
    /// Where a night opens: the middle of true darkness, else the middle of the span.
    static func darkest(_ sky: SkyConditions) -> Date {
        if let a = sky.darkStart, let b = sky.darkEnd, b > a { return a.addingTimeInterval(b.timeIntervalSince(a)/2) }
        let s = span(for: sky)
        return s.start.addingTimeInterval(s.duration/2)
    }

    // MARK: Forecast clouds

    /// The cloud cover (0…1) the immersive sky draws at `moment`: the forecast's hour around it
    /// (each hourly value stands for the half hour either side, as Open-Meteo documents), eased
    /// toward the park's usual clouds by the forecast's lead exactly as the score eases a night
    /// (`CloudBasis.forecastWeight`). Nil, and nothing drawn, when the night has no forecast at all
    /// (`.usual`) or the forecast has no value for that hour: a sky never shows invented clouds.
    /// `reference` is where the score measures that lead, the middle of the night's cloud window
    /// (`NightPlanner.night`), so every hour of a night is eased by the night's one weight and the
    /// clouds drawn near the three- and ten-day edges are the clouds scored (a forecast night's are the
    /// forecast's own, as its score's are); without it, `moment`.
    static func cloud(at moment: Date, forecast: Forecast?, basis: CloudBasis, usual: Double?, reference: Date? = nil) -> Double? {
        guard basis != .usual, let forecast else { return nil }
        let t = moment.timeIntervalSince1970
        let hour = zip(forecast.times, forecast.clouds)
            .compactMap { time, cloud -> (gap: Double, cloud: Double)? in
                guard let cloud, cloud.isFinite, (0...100).contains(cloud), abs(time-t) <= 1800 else { return nil }
                return (abs(time-t), cloud)
            }
            .min { $0.gap < $1.gap }
        guard let hour else { return nil }
        let weight = CloudBasis.forecastWeight(leadDays: (reference ?? moment).timeIntervalSince(forecast.updated)/86400)
        guard weight > 0 else { return nil }
        let counted = usual.map { weight*hour.cloud + (1-weight)*$0 } ?? hour.cloud
        return min(1, max(0, counted/100))
    }
    /// What clouds leave of the stars and the Milky Way: 1 under a clear sky, 0.1 under overcast
    /// (thin spots and gaps still show the brightest stars). Never increases with cloud.
    static func cloudDimming(_ cloud: Double) -> Double { 1-0.9*min(1, max(0, cloud.isFinite ? cloud : 0)) }
    /// Above this cover the sky also draws a soft cloud layer; below it, clouds only dim the stars.
    static let cloudLayerFrom = 0.3

    // MARK: Twilight

    /// How much of a class of stars twilight leaves visible (0…1), from the Sun's altitude in
    /// degrees. Bright stars appear around the end of civil twilight; the faintest catalogue stars
    /// near nautical; the Milky Way only as astronomical twilight ends.
    enum Layer: Sendable { case bright, middle, faint, milkyWay }
    static func visibility(_ layer: Layer, sunAltitude: Double) -> Double {
        let (from, to): (Double, Double) = switch layer {
        case .bright: (-3, -8)
        case .middle: (-6, -12)
        case .faint: (-9, -15)
        case .milkyWay: (-12, -18)
        }
        return smooth((from-sunAltitude)/(from-to))
    }
    /// Whether a planet is worth drawing and naming: 2° up or more, once the Sun is 6° down (the end of civil
    /// twilight). Venus and Jupiter can be found a little sooner, but a name in daylight would point at nothing.
    /// One rule for the iPhone's Tonight's sky and Vision Pro's.
    static func planetVisible(altitude: Double, sunAltitude: Double) -> Bool { sunAltitude <= -6 && altitude > 2 }

    // MARK: The Milky Way's core

    /// Whether the sky is dark enough to point to the Milky Way's core and it is above the horizon: most of
    /// the band shows (`visibility(.milkyWay)` above 0.3, the Sun about 14° down). A shower's radiant keeps this
    /// rule alone; the core's name has more to pass (`coreLook`).
    static func coreVisible(altitude: Double, sunAltitude: Double) -> Bool {
        altitude > 0 && visibility(.milkyWay, sunAltitude: sunAltitude) > 0.3
    }
    /// How much of the Milky Way's light survives a sky's glow, by its Bortle class (1 to 9, fractions blend): full
    /// at 1, structureless by 5, gone from 7 (Bortle 2001, in round numbers).
    static func milkyWay(bortle: Double) -> Double {
        let b = min(9, max(1, bortle))
        return b <= 7 ? max(0, pow((7-b)/6, 1.3)) : 0
    }
    /// How much a Moon lights the sky, 0 (none, or down) to 1 (full and high): its brightness falls much faster than
    /// its lit fraction (a quarter Moon is about a tenth of a full one), and a Moon low in thick air lights less.
    static func moonGlare(illumination: Double, altitude: Double) -> Double {
        pow(max(0, min(1, illumination)), 2.3)*smooth((altitude+1)/6)*(0.55+0.45*smooth(altitude/35))
    }
    /// What that moonlight leaves of the Milky Way: all of it with no Moon, about half under a quarter Moon high, 3% under a full one.
    static func milkyWayLeft(glare: Double) -> Double { 1-0.97*smooth(glare/0.4) }

    /// What there is to point to where the Milky Way's core stands.
    enum CoreLook: Sendable, Equatable {
        /// Nothing: it is down, behind the land, or lost to twilight or sky glow.
        case hidden
        /// It is up in a dark sky, but moonlight leaves under a third of it.
        case washedOut
        case seen
    }
    /// One rule for naming the core, on the iPhone's Tonight's sky and Vision Pro's, drawn and spoken: up in a sky dark
    /// enough (`coreVisible`), above the land toward it, and under a sky glow that leaves some of the Milky Way
    /// (Bortle class 5 or darker; from 6 "only overhead, if at all"); then what the Moon leaves. Each surface
    /// keeps its own form: Vision Pro says when moonlight has washed it out, the iPhone then leaves the name out.
    /// An estimate, as the park's class is: clouds are not in it.
    /// `land`: the terrain's height toward the core in degrees (`landHeight`). `bortle` nil: no sky glow counted.
    static func coreLook(altitude: Double, sunAltitude: Double, land: Double, bortle: Double?, moonAltitude: Double, moonIllumination: Double) -> CoreLook {
        guard coreVisible(altitude: altitude, sunAltitude: sunAltitude), altitude > land,
              bortle.map({ milkyWay(bortle: $0) > 0.15 }) ?? true else { return .hidden }
        return moonAltitude > 0 && milkyWayLeft(glare: moonGlare(illumination: moonIllumination, altitude: moonAltitude)) < 0.3 ? .washedOut : .seen
    }
    /// How high the real terrain stands toward an azimuth from the park's main viewing spot, in degrees; 0, a flat
    /// horizon, where Nyx has no terrain for it (`Horizon.Table.main`).
    static func landHeight(toward azimuth: Double, park: Park, table: Horizon.Table = .shared) -> Double {
        table.main(park)?.horizon.altitude(toward: azimuth) ?? 0
    }

    // MARK: The sky's colour

    /// The sky's colour away from the Sun (linear RGB, 0…1): deep blue at sunset, indigo through
    /// nautical twilight, black once the Sun is 18° down.
    static func skyColor(sunAltitude: Double) -> SIMD3<Double> {
        let stops: [(Double, SIMD3<Double>)] = [
            (5, SIMD3(0.32, 0.46, 0.72)), (0, SIMD3(0.20, 0.27, 0.48)), (-6, SIMD3(0.055, 0.07, 0.18)),
            (-12, SIMD3(0.012, 0.016, 0.05)), (-18, SIMD3(0, 0, 0.004)),
        ]
        guard sunAltitude < stops[0].0 else { return stops[0].1 }
        guard sunAltitude > stops[stops.count-1].0 else { return stops[stops.count-1].1 }
        for (upper, lower) in zip(stops, stops.dropFirst()) where sunAltitude > lower.0 {
            let t = (upper.0-sunAltitude)/(upper.0-lower.0)
            return upper.1 + (lower.1-upper.1)*t
        }
        return stops[stops.count-1].1
    }
    /// Smoothstep: 0 below 0, 1 above 1, an S-curve between.
    static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t*t*(3-2*t) }
}
