import SwiftUI

/// The sky over a park at one moment in altitude and azimuth (degrees): RealSky's bright-star
/// catalogue, a seeded field of fainter stars (denser along the Milky Way), the galactic plane,
/// the planets, the Moon, a shower's radiant, NASA's light domes, and the IAU's names and the
/// constellation figures (`SkyLore`) for what is above the horizon. Kept per park and five-minute
/// slot, so the full-screen sky can turn to face any direction, and the Bortle figure can redraw
/// it at any class, without working out the astronomy again.
nonisolated struct HorizonSky: Sendable {
    struct Star: Sendable { let altitude: Double; let azimuth: Double; let magnitude: Double; let colorIndex: Double; let seed: Double }
    struct Point: Sendable { let altitude: Double; let azimuth: Double; let brightness: Double }
    struct Mark: Sendable, Identifiable { var id: String { name }; let altitude: Double; let azimuth: Double; let name: String; let magnitude: Double }
    struct Dome: Sendable { let bearing: Double; let intensity: Double; let halfWidth: Double }
    let id: String
    let moment: Date
    let stars: [Star]
    /// Stars fainter than the catalogue (magnitude 4.5 to 7.8), placed by a fixed seed: drawn only
    /// as far as a sky's limiting magnitude allows. Their pattern is an illustration, not a catalogue.
    let dust: [Star]
    let galaxy: [[Point]]
    /// The Milky Way's bright centre in Sagittarius, when it is above the horizon.
    let core: Point?
    /// How high the real terrain stands toward the core, in degrees (`SkyDome.landHeight`); the ground drawn is flat.
    let coreLand: Double
    /// Only those worth naming at this moment (`SkyDome.planetVisible`): none in daylight or civil twilight.
    let planets: [Mark]
    let radiant: Mark?
    let moon: Mark?
    /// At this moment: what is drawn, and how much it washes out.
    let moonIllumination: Double
    /// Which side is lit: the right while waxing, the left from the southern hemisphere, as `MoonDisc` draws it.
    let moonLitRight: Bool
    /// The night's own percent lit, the one figure every surface says (`MoonPhase.percentLit`).
    let moonPercent: Int
    let domes: [Dome]
    let sunAltitude: Double
    /// The IAU's names for the brightest stars (brighter than magnitude 1.6) above the horizon,
    /// brightest first: the few the full-screen sky may label.
    var named: [Mark]=[]
    /// Constellation stick figures' lines with both stars above the horizon.
    var figures: [(Star, Star)]=[]
    /// The Sun at least 12° down: the Milky Way and light domes are drawn only then.
    var dark: Bool { sunAltitude < -12 }
    /// What there is to point to at the core, by the rule Vision Pro's sky shares (`SkyDome.coreLook`).
    /// `bortle` nil: the geometry alone, with no sky glow counted.
    func coreLook(bortle: Double?, showsMoon: Bool=true) -> SkyDome.CoreLook {
        guard let core else { return .hidden }
        return SkyDome.coreLook(altitude: core.altitude, sunAltitude: sunAltitude, land: coreLand, bortle: bortle,
                                moonAltitude: showsMoon ? moon?.altitude ?? -90 : -90, moonIllumination: moonIllumination)
    }
}
@MainActor final class HorizonSkies {
    static let shared=HorizonSkies()
    private var cache:[String:HorizonSky]=[:]
    private var recent:[String]=[]
    private let capacity=48
    /// The star names and figures matched to the catalogue, once per process.
    nonisolated static let lore=SkyLore.load(catalogue:SkyProjection.catalogue.map { (ra:$0.ra,dec:$0.dec,mag:$0.mag) })
    /// Only stars brighter than this are named on the iPhone's sky: about twenty across the year.
    nonisolated static let namedMagnitude=1.6
    /// Galactic longitude and latitude (radians) to right ascension and declination (J2000).
    nonisolated static func equatorial(l:Double,b:Double)->(ra:Double,dec:Double) {
        let rad=Double.pi/180, poleRA=192.85948*rad, poleDec=27.12825*rad, nodeL=122.93192*rad
        let dec=asin(sin(b)*sin(poleDec)+cos(b)*cos(poleDec)*cos(nodeL-l))
        let ra=poleRA+atan2(cos(b)*sin(nodeL-l),sin(b)*cos(poleDec)-cos(b)*sin(poleDec)*cos(nodeL-l))
        return (ra,dec)
    }
    /// 2,600 faint stars from a fixed seed: half spread evenly over the sky, half within about 12°
    /// of the galactic plane, magnitudes weighted toward the faint end as real star counts are.
    /// Made once per process, on whichever thread asks first.
    nonisolated private static let dustField:[(ra:Double,dec:Double,mag:Double)]={
        var state:UInt64=0x9E3779B97F4A7C15
        func next()->Double { state=state &* 6364136223846793005 &+ 1442695040888963407; return Double(state>>11)/Double(1<<53) }
        return (0..<2600).map { index in
            let l=next()*2*Double.pi
            let b:Double
            if index%2==0 { b=asin(2*next()-1) }
            else { let u=max(1e-9,next()), v=next(); b=12*Double.pi/180*sqrt(-2*log(u))*cos(2*Double.pi*v) }
            let place=HorizonSkies.equatorial(l:l,b:max(-Double.pi/2,min(Double.pi/2,b)))
            return (place.ra,place.dec,4.5+3.3*pow(next(),0.45))
        }
    }()
    /// The moment's five-minute slot, which the sky is kept by.
    nonisolated static func slot(_ instant:Date)->Date { Date(timeIntervalSince1970:(instant.timeIntervalSince1970/300).rounded(.down)*300) }
    nonisolated static func key(park:Park,at instant:Date)->String { "\(park.id)-\(Int(slot(instant).timeIntervalSince1970))" }
    func sky(park:Park,night:Date,at instant:Date)->HorizonSky {
        let key=Self.key(park:park,at:instant)
        if let cached=cache[key] { return cached }
        let sky=Self.build(park:park,night:night,at:instant,lights:SkyProjection.shared.lightSources(park))
        store(sky)
        return sky
    }
    /// Whether a sky is already kept, so work done ahead skips it.
    func holds(_ key:String)->Bool { cache[key] != nil }
    /// Keeps a sky built elsewhere (ahead of time, off the main thread); one already kept stays.
    func store(_ sky:HorizonSky) {
        guard cache[sky.id] == nil else { return }
        cache[sky.id]=sky
        recent.append(sky.id)
        if recent.count>capacity { let gone=recent.removeFirst(); cache[gone]=nil; tintCache[gone]=nil }
    }
    /// Builds a sky on any thread. `conditions`: the night's astronomy when the caller already has it
    /// (`PlanModel`'s, from the same engine); `lights`: the park's light sources. Pure: the same
    /// inputs give the same sky wherever it is built.
    nonisolated static func build(park:Park,night:Date,at instant:Date,conditions:SkyConditions?=nil,lights:[SkyProjection.LightSource])->HorizonSky {
        let slot=Self.slot(instant)
        let key=Self.key(park:park,at:instant)
        let engine=AstronomyEngine(), conditions=conditions ?? engine.conditions(for:park,on:park.evening(night)), rad=Double.pi/180
        // Sidereal time once for the slot, not once per star (identical results).
        let sidereal=engine.localSidereal(date:slot,park:park)
        func horizontal(_ ra:Double,_ dec:Double)->(altitude:Double,azimuth:Double) { engine.horizontal(localSidereal:sidereal,latitude:park.latitude,ra:ra,dec:dec) }
        var stars:[HorizonSky.Star]=[]
        for (index,star) in SkyProjection.catalogue.filter({ $0.mag<9 }).enumerated() {
            let h=horizontal(star.ra,star.dec)
            guard h.altitude > -2 else { continue }
            stars.append(.init(altitude:h.altitude,azimuth:h.azimuth,magnitude:star.mag,colorIndex:max(-0.4,min(2,star.bv)),seed:Double(index%97)/97))
        }
        var dust:[HorizonSky.Star]=[]
        for (index,star) in dustField.enumerated() {
            let h=horizontal(star.ra,star.dec)
            guard h.altitude > -1 else { continue }
            dust.append(.init(altitude:h.altitude,azimuth:h.azimuth,magnitude:star.mag,colorIndex:0.6,seed:Double(index%89)/89))
        }
        // The galactic plane, brightest toward the core (l = 0), faintest toward the anticentre.
        var segments:[[HorizonSky.Point]]=[], current:[HorizonSky.Point]=[]
        // The core stands where every surface points to it (Sagittarius A*, a few hundredths of a degree from l = 0).
        let centre=horizontal(SkyAlmanac.coreRA,SkyAlmanac.coreDec)
        let core=centre.altitude>0 ? HorizonSky.Point(altitude:centre.altitude,azimuth:centre.azimuth,brightness:1) : nil
        for step in 0...180 {
            let l=Double(step)*2*rad
            let place=Self.equatorial(l:l,b:0)
            let h=horizontal(place.ra,place.dec)
            let point=HorizonSky.Point(altitude:h.altitude,azimuth:h.azimuth,brightness:0.35+0.65*pow((1+cos(l))/2,2))
            if h.altitude > -10 { current.append(point) } else if !current.isEmpty { segments.append(current); current=[] }
        }
        if !current.isEmpty { segments.append(current) }
        let sun=engine.solarAltitude(at:slot,park:park)
        var planets:[HorizonSky.Mark]=[]
        let almanac=SkyAlmanac()
        for planet in SkyAlmanac.Planet.allCases {
            let position=almanac.position(of:planet,at:slot), h=horizontal(position.ra,position.dec)
            if SkyDome.planetVisible(altitude:h.altitude,sunAltitude:sun) { planets.append(.init(altitude:h.altitude,azimuth:h.azimuth,name:planet.name,magnitude:position.magnitude)) }
        }
        var radiant:HorizonSky.Mark?
        if let shower=ShowerRadiant(WhatsUp.Events(park:park,sky:conditions).shower,sky:conditions) {
            let h=horizontal(shower.ra,shower.dec)
            if h.altitude>0 { radiant=HorizonSky.Mark(altitude:h.altitude,azimuth:h.azimuth,name:shower.name,magnitude:0) }
        }
        let lunar=engine.equatorial(of:.moon,at:slot), m=horizontal(lunar.ra,lunar.dec), phase=engine.moonPhase(at:slot)
        let moon:HorizonSky.Mark? = m.altitude > -0.5 ? .init(altitude:m.altitude,azimuth:m.azimuth,name:String(localized:"Moon"),magnitude:-12) : nil
        let domes=lights.compactMap { source -> HorizonSky.Dome? in
            let amount=source.share*source.glow
            guard amount>=0.01 else { return nil }
            return .init(bearing:source.bearing,intensity:min(1,(amount/4).squareRoot()),halfWidth:10+20*source.share)
        }
        // Names and figures from the catalogue rows SkyLore matched, only above the horizon.
        let catalogue=SkyProjection.catalogue, lore=Self.lore
        var placed:[Int:HorizonSky.Star]=[:]
        func place(_ row:Int)->HorizonSky.Star? {
            if let known=placed[row] { return known }
            guard catalogue.indices.contains(row) else { return nil }
            let star=catalogue[row], h=horizontal(star.ra,star.dec)
            let result=HorizonSky.Star(altitude:h.altitude,azimuth:h.azimuth,magnitude:star.mag,colorIndex:star.bv,seed:0)
            placed[row]=result
            return result
        }
        let named=lore.stars.filter { $0.magnitude<Self.namedMagnitude }.compactMap { star -> HorizonSky.Mark? in
            guard let p=place(star.row), p.altitude>0 else { return nil }
            return HorizonSky.Mark(altitude:p.altitude,azimuth:p.azimuth,name:star.name,magnitude:p.magnitude)
        }.sorted { $0.magnitude<$1.magnitude }
        let figures=lore.lines.compactMap { line -> (HorizonSky.Star,HorizonSky.Star)? in
            guard let a=place(line.0), let b=place(line.1), a.altitude>0, b.altitude>0 else { return nil }
            return (a,b)
        }
        return HorizonSky(id:key,moment:slot,stars:stars,dust:dust,galaxy:segments,core:core,coreLand:SkyDome.landHeight(toward:centre.azimuth,park:park),
                          planets:planets,radiant:radiant,moon:moon,moonIllumination:phase.illumination,moonLitRight:phase.waxing != (park.latitude<0),
                          moonPercent:conditions.moon.percentLit,domes:domes,sunAltitude:sun,named:named,figures:figures)
    }
    /// Star colours by sky, for the ink they were resolved over; let go with their sky.
    private var tintCache:[String:(ink:Color,tints:[Color])]=[:]
    /// A sky's catalogue-star colours over `ink`, in the order of `stars`, resolved once
    /// (`SkyTint.resolved`): turning the sky redraws every star each frame of the drag.
    func tints(_ sky:HorizonSky,ink:Color)->[Color] {
        if let kept=tintCache[sky.id], kept.ink==ink, kept.tints.count==sky.stars.count { return kept.tints }
        let tints=SkyTint.resolved(sky.stars.map(\.colorIndex),ink:ink)
        tintCache[sky.id]=(ink,tints)
        return tints
    }
}

/// A park page's two skies for a run of nights (the real sky behind the page, `RealSky`, and the
/// sky window's picture, `SkyWindowCard`), built off the main thread before they are asked for, so
/// a night chosen on the river finds both ready instead of building about 4,600 stars on the main
/// thread. Built by the same functions, from the same inputs, as on demand: the skies are identical.
@MainActor enum SkyAhead {
    /// `trusted`: the nights' astronomy comes from `AstronomyEngine` (always, outside tests), so it
    /// can stand in for working it out again. Nearest nights first; stops when the page goes.
    static func prepare(_ nights:[Night],trusted:Bool) async {
        let projection=SkyProjection.shared, horizon=HorizonSkies.shared
        for night in nights {
            guard !Task.isCancelled else { return }
            let park=night.park, moment=SkyWindowCard.moment(night.sky)
            let real = !projection.holds(SkyProjection.key(park:park,night:night.id)), window = !horizon.holds(HorizonSkies.key(park:park,at:moment))
            guard real || window else { continue }
            let id=night.id, conditions=trusted ? night.sky : nil, lights=projection.lightSources(park)
            let built=await Task.detached(priority:.utility) {
                (real ? SkyProjection.build(park:park,night:id,conditions:conditions,lights:lights) : nil,
                 window ? HorizonSkies.build(park:park,night:id,at:moment,conditions:conditions,lights:lights) : nil)
            }.value
            if let sky=built.0 { projection.store(sky) }
            if let sky=built.1 { horizon.store(sky) }
        }
    }
}

/// How light pollution changes what an eye can see, class by class (Bortle 2001, in round
/// numbers): the faintest star, how much of the Milky Way survives, and how high and bright the
/// glow climbs from the horizon. For drawing an illustration; Nyx never measures a sky.
nonisolated enum BortleScale {
    /// Faintest naked-eye star, for a class between 1 and 9 (fractions blend neighbours).
    static func limitingMagnitude(_ bortle:Double)->Double { 7.8-0.475*(clamped(bortle)-1) }
    /// How much of the Milky Way's light survives: full at 1, structureless by 5, gone from 7 (shared with Vision Pro's sky).
    static func milkyWay(_ bortle:Double)->Double { SkyDome.milkyWay(bortle:bortle) }
    /// How high the glow climbs above the horizon, in degrees.
    static func glowHeight(_ bortle:Double)->Double { let b=clamped(bortle); return b<=1 ? 0 : min(90,pow(b-1,1.55)*3.6) }
    /// How bright that glow is at the horizon, 0…1.
    static func glowStrength(_ bortle:Double)->Double { let b=clamped(bortle); return b<=1 ? 0 : min(0.5,0.035*(b-1)+0.004*pow(b-1,2)) }
    /// A lift of the whole sky toward grey, from about class 6.
    static func skyLift(_ bortle:Double)->Double { max(0,(clamped(bortle)-5.5)*0.03) }
    static func clamped(_ bortle:Double)->Double { min(9,max(1,bortle)) }
    static func name(_ bortle:Int)->String {
        switch bortle {
        case ...1: String(localized:"Excellent dark-sky site")
        case 2: String(localized:"Typical truly dark site")
        case 3: String(localized:"Rural sky")
        case 4: String(localized:"Rural to suburban transition")
        case 5: String(localized:"Suburban sky")
        case 6: String(localized:"Bright suburban sky")
        case 7: String(localized:"Suburban to urban transition")
        case 8: String(localized:"City sky")
        default: String(localized:"Inner-city sky")
        }
    }
    /// One thing you can check with your own eyes, for the journal's observed class.
    static func cue(_ bortle:Int)->String {
        switch bortle {
        case ...1: String(localized:"The Milky Way is bright enough to cast faint shadows, and the zodiacal light is easy to see.")
        case 2: String(localized:"The summer Milky Way shows fine structure, and clouds look like black holes in the stars.")
        case 3: String(localized:"Some light glows low on the horizon, but the Milky Way still looks complex overhead.")
        case 4: String(localized:"Light domes rise in several directions; the Milky Way fades toward the horizon.")
        case 5: String(localized:"The Milky Way is faint overhead and gone near the horizon.")
        case 6: String(localized:"The Milky Way shows only overhead, if at all, and the sky glows gray well above the horizon.")
        case 7: String(localized:"No Milky Way; the whole sky has a gray-white glow.")
        case 8: String(localized:"The sky glows white or orange, bright enough to read by.")
        default: String(localized:"Only the Moon, the planets and a few bright stars remain.")
        }
    }
}

/// What the sky canvas draws, and how.
nonisolated struct PanoramaOptions: Equatable, Sendable {
    /// The azimuth at the centre of the view, degrees from north.
    var facing: Double
    /// The altitude at the centre of the view, degrees.
    var centreAltitude: Double=40
    /// Stereographic units across the view's height: larger is wider-angle.
    var span: Double=2.6
    var labels=true
    /// A Bortle class (1…9, fractions blend) for how much light pollution to draw; nil draws the
    /// geometry alone.
    var bortle: Double?=nil
    var showsMoon=true
    var nightVision=false
    /// How far eyes have adapted to the dark, 0…1. Below 1 the faintest stars are held back (only
    /// the brightest show near 0) and the Milky Way gathers last, from 0.7. Planets, the Moon and
    /// the light domes are drawn whole at any value. An illustration of the order stars arrive in,
    /// not of its timing: real adaptation takes 20 to 30 minutes.
    var adaptation: Double=1
    /// Where names may start, in points from the top: below a header floating over the sky.
    /// Figures fade out above it, so no hairline runs through the header's words.
    var labelTop: Double=0
}
/// Altitude and azimuth to a point on the view: a stereographic projection around the centre.
nonisolated struct SkyFrame: Sendable {
    let facing: Double
    let centre: Double
    let size: CGSize
    let scale: Double
    init(options:PanoramaOptions,size:CGSize) {
        facing=options.facing; centre=options.centreAltitude; self.size=size; scale=size.height/options.span
    }
    func point(_ altitude:Double,_ azimuth:Double)->CGPoint? {
        let rad=Double.pi/180, a=altitude*rad, c=centre*rad, d=(azimuth-facing)*rad
        let denominator=1+sin(c)*sin(a)+cos(c)*cos(a)*cos(d)
        guard denominator>0.12 else { return nil }
        let k=2/denominator
        return CGPoint(x:size.width/2+k*cos(a)*sin(d)*scale,y:size.height*0.5-k*(cos(c)*sin(a)-sin(c)*cos(a)*cos(d))*scale)
    }
    /// Degrees of azimuth a horizontal drag of one point turns, near the middle of the view.
    var degreesPerPoint: Double { 180/Double.pi/scale }
    func visible(_ p:CGPoint,margin:Double=8)->Bool { p.x > -margin && p.x<size.width+margin && p.y > -margin && p.y<size.height+margin }
}

/// The sky drawn: background and twilight, light pollution, light domes, the Milky Way, faint and
/// bright stars, planets, the Moon and a radiant, then the ground, compass points and names.
struct PanoramaCanvas: View {
    @Environment(\.nyx) private var palette
    let sky: HorizonSky
    var options: PanoramaOptions
    var body: some View {
        let ink=palette.ink, highContrast=palette.highContrast, stroke=palette.stroke
        let tints=HorizonSkies.shared.tints(sky,ink:ink)
        Canvas { context,size in PanoramaCanvas.draw(sky:sky,options:options,ink:ink,highContrast:highContrast,stroke:stroke,tints:tints,in:&context,size:size) }
            // Names and compass points stop growing here, where they would bury their stars; VoiceOver reads the sky in full.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .background(Color.black)
            .accessibilityIgnoresInvertColors()
    }
    /// `highContrast` and `stroke` (Bold Text) set the figures' hairlines; nothing else depends on them.
    /// `tints`: the stars' colours over `ink` already resolved (`HorizonSkies.tints`), in the order of
    /// `sky.stars`; without them each star's tint is worked out as it is drawn.
    static func draw(sky:HorizonSky,options:PanoramaOptions,ink:Color,highContrast:Bool=false,stroke:Double=1,tints:[Color]?=nil,in context:inout GraphicsContext,size:CGSize) {
        let frame=SkyFrame(options:options,size:size)
        let bortle=options.bortle
        // Twilight and moonlight wash out faint stars, as light pollution does.
        let twilight=max(0,min(1,(sky.sunAltitude+18)/12))
        let moonWash=options.showsMoon ? (sky.moon.map { max(0,min(1,$0.altitude/25)) } ?? 0)*sky.moonIllumination : 0
        let skyLimit=PanoramaCanvas.skyLimit(sky:sky,options:options)
        let adaptation=max(0,min(1,options.adaptation))
        let limit=PanoramaCanvas.adaptedLimit(skyLimit,adaptation:adaptation)
        let milkyWay=(bortle.map(BortleScale.milkyWay) ?? 0.85)*(sky.dark ? 1 : 0)*(1-0.85*moonWash)*PanoramaCanvas.milkyWayGathered(adaptation)
        let horizonY=frame.point(0,options.facing)?.y ?? size.height*0.8
        // The sky itself: near black, lifted by twilight, moonlight and city light toward the horizon.
        let lift=0.08*twilight+0.06*moonWash+(bortle.map(BortleScale.skyLift) ?? 0)
        let zenith=Color(red:0.004+lift*0.5,green:0.008+lift*0.6,blue:0.03+lift*0.9)
        let low=Color(red:0.02+lift*0.9,green:0.025+lift*0.9,blue:0.07+lift*1.1)
        context.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:[zenith,low]),startPoint:.zero,endPoint:CGPoint(x:0,y:horizonY)))
        // Light pollution: a warm glow climbing from the whole horizon.
        if let bortle, BortleScale.glowStrength(bortle)>0 {
            let top=frame.point(BortleScale.glowHeight(bortle),options.facing)?.y ?? 0
            let warm=Color(red:1,green:0.72,blue:0.45)
            let strength=BortleScale.glowStrength(bortle)
            context.fill(Path(CGRect(x:0,y:min(top,horizonY-1),width:size.width,height:max(1,horizonY-min(top,horizonY-1)))),
                         with:.linearGradient(Gradient(stops:[.init(color:warm.opacity(0),location:0),.init(color:warm.opacity(strength*0.45),location:0.6),.init(color:warm.opacity(strength),location:1)]),
                                              startPoint:CGPoint(x:0,y:top),endPoint:CGPoint(x:0,y:horizonY)))
        }
        // NASA's light domes at their bearings, when the sky is dark enough for them to show.
        if sky.dark {
            let warm=Color(red:1,green:0.64,blue:0.36)
            for dome in sky.domes {
                guard let base=frame.point(0,dome.bearing), let top=frame.point(14,dome.bearing), let left=frame.point(0,dome.bearing-dome.halfWidth), let right=frame.point(0,dome.bearing+dome.halfWidth) else { continue }
                let rx=max(2,hypot(right.x-left.x,right.y-left.y)/2), ry=max(2,hypot(top.x-base.x,top.y-base.y))
                guard base.x > -rx, base.x<size.width+rx else { continue }
                let peak=0.06+0.24*dome.intensity
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius:max(2,ry*0.08)))
                    layer.translateBy(x:base.x,y:base.y)
                    layer.scaleBy(x:rx/ry,y:1)
                    layer.fill(Path(ellipseIn:CGRect(x:-ry,y:-ry,width:ry*2,height:ry*2)),with:.radialGradient(Gradient(stops:[.init(color:warm.opacity(peak),location:0),.init(color:warm.opacity(peak*0.4),location:0.45),.init(color:warm.opacity(0),location:1)]),center:.zero,startRadius:0,endRadius:ry))
                }
            }
        }
        // The Milky Way: a broad soft band and a brighter spine, brightest toward the core.
        if milkyWay>0.01 {
            let band=frame.scale*0.34
            for (width,blur,strength) in [(band,band*0.22,0.10),(band*0.42,band*0.1,0.12)] {
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius:blur))
                    for segment in sky.galaxy {
                        var path=Path(), drawing=false, total=0.0, count=0.0
                        for point in segment {
                            guard let p=frame.point(point.altitude,point.azimuth), abs(p.x-size.width/2)<size.width*2 else { drawing=false; continue }
                            if drawing { path.addLine(to:p) } else { path.move(to:p); drawing=true }
                            total+=point.brightness; count+=1
                        }
                        guard count>1 else { continue }
                        glow.stroke(path,with:.color(ink.opacity(strength*milkyWay*total/count*1.6)),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
                    }
                }
            }
            if let core=sky.core, let p=frame.point(core.altitude,core.azimuth) {
                let r=frame.scale*0.2
                context.fill(Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)),with:.radialGradient(Gradient(colors:[ink.opacity(0.2*milkyWay),ink.opacity(0)]),center:p,startRadius:0,endRadius:r))
            }
        }
        // Constellation figures, only on the labelled sky: hairlines that stop short of their stars,
        // each line only as visible as its fainter star, and all of them last as eyes adapt.
        let arrived=PanoramaCanvas.figuresArrived(limit:limit,skyLimit:skyLimit)
        if options.labels, arrived>0.01 { context.drawLayer { context in
            let width=0.6*stroke, strength=(highContrast ? 0.3 : 0.16)*arrived
            if options.labelTop>0 {
                let top=options.labelTop
                context.clipToLayer { mask in
                    mask.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:1)]),startPoint:CGPoint(x:0,y:top*0.7),endPoint:CGPoint(x:0,y:top+24)))
                }
            }
            for (a,b) in sky.figures {
                let fade=min(1,max(0,limit-max(a.magnitude,b.magnitude)))
                guard fade>0.01, let p=frame.point(a.altitude,a.azimuth), let q=frame.point(b.altitude,b.azimuth), frame.visible(p,margin:200) || frame.visible(q,margin:200) else { continue }
                let length=hypot(q.x-p.x,q.y-p.y)
                guard length>12, length<size.height else { continue }
                let ux=(q.x-p.x)/length, uy=(q.y-p.y)/length
                var line=Path()
                line.move(to:CGPoint(x:p.x+ux*4,y:p.y+uy*4))
                line.addLine(to:CGPoint(x:q.x-ux*4,y:q.y-uy*4))
                context.stroke(line,with:.color(ink.opacity(strength*fade)),style:StrokeStyle(lineWidth:width,lineCap:.round))
            }
        } }
        // Faint stars, as far as the sky's limiting magnitude reaches; dimmer as they near it.
        // A brighter sky also lowers every star's contrast against it.
        let contrast=1-0.07*((bortle ?? 3)-1)
        for star in sky.dust where star.magnitude<limit {
            guard let p=frame.point(star.altitude,star.azimuth), frame.visible(p) else { continue }
            let fade=min(1,(limit-star.magnitude)/0.9)*contrast
            let d=0.8+0.6*(1-(star.magnitude-4.5)/3.3)
            context.fill(Path(ellipseIn:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d)),with:.color(ink.opacity(0.5*fade)))
        }
        let resolved=tints.flatMap { $0.count==sky.stars.count ? $0 : nil }
        for (index,star) in sky.stars.enumerated() where star.magnitude<limit {
            guard let p=frame.point(star.altitude,star.azimuth), frame.visible(p) else { continue }
            let fade=min(1,max(0,limit-star.magnitude))*contrast
            let d=max(1.1,3.9-0.6*star.magnitude)
            let brightness=max(0.4,min(1,1.25-0.15*star.magnitude))*fade
            let color=resolved?[index] ?? SkyTint.star(star.colorIndex,ink:ink)
            if star.magnitude<1.2 {
                let r=d*2.4
                context.fill(Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)),with:.radialGradient(Gradient(colors:[color.opacity(0.25*fade),.clear]),center:p,startRadius:0,endRadius:r))
            }
            context.fill(Path(ellipseIn:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d)),with:.color(color.opacity(brightness)))
        }
        // Planets: warm points as bright as the brightest stars.
        let warm=SkyTint.planet(ink:ink)
        for planet in sky.planets {
            guard let p=frame.point(planet.altitude,planet.azimuth), frame.visible(p) else { continue }
            let d=max(3.2,min(5.4,4.4-0.4*planet.magnitude))
            context.fill(Path(ellipseIn:CGRect(x:p.x-d*1.6,y:p.y-d*1.6,width:d*3.2,height:d*3.2)),with:.radialGradient(Gradient(colors:[warm.opacity(0.25),warm.opacity(0)]),center:p,startRadius:0,endRadius:d*1.6))
            context.fill(Path(ellipseIn:CGRect(x:p.x-d/2,y:p.y-d/2,width:d,height:d)),with:.color(warm))
        }
        if let radiant=sky.radiant, sky.dark, let p=frame.point(radiant.altitude,radiant.azimuth) {
            var rays=Path()
            for i in 0..<10 {
                let angle=Double(i)*Double.pi/5+0.3, inner=7.0, outer=inner+(i%2==0 ? 13 : 8)
                rays.move(to:CGPoint(x:p.x+inner*cos(angle),y:p.y+inner*sin(angle)))
                rays.addLine(to:CGPoint(x:p.x+outer*cos(angle),y:p.y+outer*sin(angle)))
            }
            context.stroke(rays,with:.color(ink.opacity(options.nightVision ? 0.8 : 0.55)),style:StrokeStyle(lineWidth:0.8,lineCap:.round))
        }
        if options.showsMoon, let moon=sky.moon, let p=frame.point(moon.altitude,moon.azimuth), frame.visible(p,margin:30) {
            let r=7.0, lit=sky.moonIllumination
            context.fill(Path(ellipseIn:CGRect(x:p.x-r*5,y:p.y-r*5,width:r*10,height:r*10)),with:.radialGradient(Gradient(colors:[ink.opacity(0.18*lit),ink.opacity(0)]),center:p,startRadius:r,endRadius:r*5))
            context.fill(Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)),with:.color(Color(white:0.12)))
            context.fill(MoonDisc.litPath(center:p,radius:r,illumination:lit,litRight:sky.moonLitRight,samples:32),with:.color(ink))
        }
        // The ground: everything below the horizon, dark, with a faint edge.
        var ground=Path(), edge=Path(), started=false
        for step in stride(from:-110.0,through:110,by:4) {
            guard let p=frame.point(0,options.facing+step) else { continue }
            if started { ground.addLine(to:p); edge.addLine(to:p) } else { ground.move(to:CGPoint(x:p.x,y:size.height+10)); ground.addLine(to:p); edge.move(to:p); started=true }
        }
        if started, let last=ground.currentPoint {
            ground.addLine(to:CGPoint(x:last.x,y:size.height+10)); ground.closeSubpath()
            context.fill(ground,with:.color(Color(red:0.012,green:0.012,blue:0.02)))
            context.stroke(edge,with:.color(ink.opacity(0.22)),lineWidth:0.6)
        }
        guard options.labels else { return }
        // Compass points just under the horizon.
        let points=[(0.0,String(localized:"N")),(45,String(localized:"NE")),(90,String(localized:"E")),(135,String(localized:"SE")),(180,String(localized:"S")),(225,String(localized:"SW")),(270,String(localized:"W")),(315,String(localized:"NW"))]
        for (azimuth,name) in points {
            guard let p=frame.point(0,azimuth), p.x>16, p.x<size.width-16 else { continue }
            let text=context.resolve(Text(name).font(.system(azimuth.truncatingRemainder(dividingBy:90)==0 ? .callout : .caption,design:.serif).weight(.semibold)).foregroundStyle(ink.opacity(options.nightVision ? 0.96 : azimuth.truncatingRemainder(dividingBy:90)==0 ? 0.9 : 0.6)))
            let s=text.measure(in:size)
            // A fixed step under the horizon, so larger letters grow downward, never over the line.
            context.draw(text,at:CGPoint(x:p.x,y:min(size.height-s.height/2-4,p.y+6+s.height/2)))
        }
        // Names, brightest first, never over one another.
        var taken:[CGRect]=[]
        func label(_ name:String,at p:CGPoint,gap:Double,opacity:Double=options.nightVision ? 0.96 : 0.92) {
            let text=context.resolve(Text(name).font(.system(.footnote,design:.serif)).foregroundStyle(ink.opacity(opacity)))
            let s=text.measure(in:size)
            // `gap` places the name's centre at the default size; larger names keep the same edge clear of the mark.
            let lift=gap-8+s.height/2
            for spot in [CGPoint(x:p.x,y:p.y-lift),CGPoint(x:p.x,y:p.y+lift),CGPoint(x:p.x+gap/2+s.width/2+4,y:p.y)] {
                let rect=CGRect(x:spot.x-s.width/2,y:spot.y-s.height/2,width:s.width,height:s.height).insetBy(dx:-3,dy:-1)
                guard rect.minX>=4, rect.maxX<=size.width-4, rect.minY>=max(4,options.labelTop), rect.maxY<=horizonY, !taken.contains(where:{ $0.intersects(rect) }) else { continue }
                taken.append(rect)
                context.drawLayer { layer in layer.addFilter(.shadow(color:.black,radius:3)); layer.draw(text,at:spot) }
                return
            }
        }
        if options.showsMoon, let moon=sky.moon, let p=frame.point(moon.altitude,moon.azimuth), frame.visible(p) { label(moon.name,at:p,gap:18) }
        for planet in sky.planets.sorted(by:{ $0.magnitude<$1.magnitude }) { if let p=frame.point(planet.altitude,planet.azimuth), frame.visible(p) { label(planet.name,at:p,gap:14) } }
        // Named only where there is something to see (`SkyDome.coreLook`), and once most of the band has gathered.
        if sky.coreLook(bortle:bortle,showsMoon:options.showsMoon) == .seen, PanoramaCanvas.milkyWayGathered(adaptation)>0.3, let core=sky.core, let p=frame.point(core.altitude,core.azimuth), frame.visible(p) { label(String(localized:"Milky Way core"),at:p,gap:frame.scale*0.12) }
        if let radiant=sky.radiant, sky.dark, let p=frame.point(radiant.altitude,radiant.azimuth), frame.visible(p) { label(radiant.name,at:p,gap:24) }
        // Then the brightest named stars, quieter than the planets, each as it arrives; as legible as
        // the planets in night vision and under Increase Contrast.
        let peak=PanoramaCanvas.starNameOpacity(nightVision:options.nightVision,highContrast:highContrast)
        for star in labelledStars(sky:sky,options:options,size:size) where star.magnitude<limit {
            guard let p=frame.point(star.altitude,star.azimuth) else { continue }
            label(star.name,at:p,gap:13,opacity:peak*min(1,limit-star.magnitude))
        }
    }
    /// The faintest star the sky shows once eyes have adapted: the Bortle class's limit, less what
    /// twilight and moonlight wash out. The last bright stars go as the Sun climbs from 6° to 3° below the horizon,
    /// where Vision Pro's go too (`SkyDome.visibility(.bright)`): from there, and in daylight, none is drawn or named.
    nonisolated static func skyLimit(sky:HorizonSky,options:PanoramaOptions)->Double {
        let twilight=max(0,min(1,(sky.sunAltitude+18)/12)), day=max(0,min(1,(sky.sunAltitude+6)/3))
        let moonWash=options.showsMoon ? (sky.moon.map { max(0,min(1,$0.altitude/25)) } ?? 0)*sky.moonIllumination : 0
        return (options.bortle.map(BortleScale.limitingMagnitude) ?? 6.6)-2.2*moonWash-4*twilight-6*day
    }
    /// A fully arrived star name's opacity: 0.7 so planets read first, but 0.96 (the planets' own)
    /// in night vision, where the red filter would take 0.7 below 4.5:1 on black (0.92 for protan eyes), and full ink under
    /// Increase Contrast, whose brighter red passes for protan eyes only at full strength.
    nonisolated static func starNameOpacity(nightVision:Bool,highContrast:Bool)->Double {
        highContrast ? 1 : nightVision ? 0.96 : 0.7
    }
    /// At most this many star names on the sky at once.
    nonisolated static let starLabels=6
    /// The named stars the view may label: the brightest six in view, above the horizon.
    nonisolated static func labelledStars(sky:HorizonSky,options:PanoramaOptions,size:CGSize)->[HorizonSky.Mark] {
        let frame=SkyFrame(options:options,size:size)
        return Array(sky.named.filter { $0.altitude>0 && frame.point($0.altitude,$0.azimuth).map { frame.visible($0,margin:-8) && $0.y>options.labelTop } == true }.prefix(starLabels))
    }
    /// How far the figures have arrived, 0…1: they wait until the adapting eye reaches within 1.5
    /// magnitudes of the sky's own limit, so they come in last, with the faintest stars.
    nonisolated static func figuresArrived(limit:Double,skyLimit:Double)->Double {
        SkyDome.smooth((limit-(skyLimit-1.5))/1.5)
    }
    /// The limiting magnitude while eyes adapt: at 0 nothing fainter than magnitude −1.5 (no star
    /// at all), rising to the sky's own limit at 1, so the brightest stars arrive first.
    nonisolated static func adaptedLimit(_ limit:Double,adaptation:Double)->Double {
        min(limit,-1.5+max(0,min(1,adaptation))*(limit+1.5))
    }
    /// How much of the Milky Way shows while eyes adapt: none until 0.7, all of it at 1 (smoothstep).
    nonisolated static func milkyWayGathered(_ adaptation:Double)->Double {
        SkyDome.smooth((adaptation-0.7)/0.3)
    }
    /// What is up and where, for VoiceOver: "Facing south at 11:40 PM. Jupiter, high in the southeast. …"
    /// `size` is the view's, for which named stars are in view (as `labelledStars`). The floating
    /// header is ignored here: a star under the title is still in the sky, so the summary does not
    /// shrink as text grows.
    static func summary(sky:HorizonSky,facing:Double,park:Park,bortle:Double?,size:CGSize=CGSize(width:390,height:800))->String {
        // Closed here, not in the catalog: a time that ends in "p.m." takes no second period.
        var lines=[Sentences.end(String(localized:"Facing \(Compass.name(facing)), \(park.time(sky.moment))"))]
        if sky.sunAltitude > -0.833 { lines.append(Sentences.end(SkyPhase.name(sunAltitude:sky.sunAltitude))) }
        else if sky.sunAltitude > -6 { lines.append(String(localized:"The Sun is barely down; the sky is still bright.")) }
        else if !sky.dark { lines.append(String(localized:"The sky is still in twilight.")) }
        func place(_ mark:(altitude:Double,azimuth:Double))->String {
            mark.altitude>=50 ? String(localized:"high in the \(Compass.name(mark.azimuth))")
                : mark.altitude<15 ? String(localized:"low in the \(Compass.name(mark.azimuth))")
                : String(localized:"partway up in the \(Compass.name(mark.azimuth))")
        }
        if let moon=sky.moon, moon.altitude>0 { lines.append(String(localized:"The Moon, \(sky.moonPercent) percent lit, \(place((moon.altitude,moon.azimuth))).")) }
        for planet in sky.planets.sorted(by:{ $0.magnitude<$1.magnitude }) { lines.append(Sentences.end(Phrase.clauses([planet.name,place((planet.altitude,planet.azimuth))]))) }
        if sky.coreLook(bortle:bortle) == .seen, let core=sky.core { lines.append(String(localized:"The Milky Way's core, \(place((core.altitude,core.azimuth))).")) }
        if let radiant=sky.radiant, sky.dark { lines.append(Sentences.end(Phrase.clauses([radiant.name,place((radiant.altitude,radiant.azimuth))]))) }
        let view=PanoramaOptions(facing:facing,bortle:bortle)
        for star in labelledStars(sky:sky,options:view,size:size) where star.magnitude<skyLimit(sky:sky,options:view) {
            lines.append(String(localized:"\(star.name), a bright star, \(place((star.altitude,star.azimuth)))."))
        }
        if sky.dark, !sky.domes.isEmpty {
            let toward=sky.domes.sorted { $0.intensity>$1.intensity }.prefix(3).map { Compass.name($0.bearing) }
            lines.append(String(localized:"Town light glows on the horizon toward the \(Array(Set(toward)).sorted().formatted(.list(type:.and))).")) 
        }
        return Sentences.join(lines)
    }
}
#Preview("Panorama • south at midnight") {
    let m=PlanModel()
    if let p=m.home {
        let night=m.night(p)
        let sky=HorizonSkies.shared.sky(park:p,night:night.id,at:night.sky.darkStart.map { $0.addingTimeInterval(3*3600) } ?? night.id)
        PanoramaCanvas(sky:sky,options:PanoramaOptions(facing:180,bortle:Double(p.bortleEstimate))).ignoresSafeArea()
    }
}
#Preview("Panorama • eyes adapting (0.45)") {
    let m=PlanModel()
    if let p=m.home {
        let night=m.night(p)
        let sky=HorizonSkies.shared.sky(park:p,night:night.id,at:night.sky.darkStart.map { $0.addingTimeInterval(3*3600) } ?? night.id)
        PanoramaCanvas(sky:sky,options:PanoramaOptions(facing:180,bortle:Double(p.bortleEstimate),adaptation:0.45)).ignoresSafeArea()
    }
}
#Preview("Panorama • Bortle 8") {
    let m=PlanModel()
    if let p=m.home {
        let night=m.night(p)
        let sky=HorizonSkies.shared.sky(park:p,night:night.id,at:night.sky.darkStart.map { $0.addingTimeInterval(3*3600) } ?? night.id)
        PanoramaCanvas(sky:sky,options:PanoramaOptions(facing:180,labels:false,bortle:8)).frame(height:300)
    }
}
