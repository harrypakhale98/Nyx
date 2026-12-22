import SwiftUI

/// The meteor shower's night as a picture, in the sky arc's own language (`SkyArcPicture`): the radiant climbs and
/// falls across the hours, the Moon keeps its path and its light, the best moment is an hour of amber, and
/// meteors leave the point the radiant stands at then, as many as the shower is expected to bring, an hour of
/// them in three minutes. Still under Reduce Motion, with ten minutes of them drawn at once. A park that
/// closes every night has no moment to name, so no band and no meteors there: only how the sky moves.
struct ShowerSky: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.skyResting) private var resting
    @MotionReduced private var reduceMotion: Bool
    let row: ShowerPlan.Row
    /// The chart's width, so a wide column draws a taller night, as the sky arc does.
    @State private var width=0.0
    /// False while the picture is scrolled out of view, so nothing falls where nobody looks.
    @State private var visible=true
    private var night:Night { row.night }
    private var height:Double { SkyArc.height(width:width) }
    private var window:(start:Date,end:Date) { ArcTouch.window(night) }
    /// Drawn once and left: motion turned down, bright moving light turned down, or the device asked for less.
    private var still:Bool { reduceMotion || access.reduceHighlighting || access.reducedResources || PowerState.shared.lowPower || PowerState.shared.thermalSerious }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Eyebrow(text:"The shower across the night")
            VStack(alignment:.leading,spacing:14) {
                picture
                key
                VStack(alignment:.leading,spacing:6) {
                    Text("The radiant is the point the meteors seem to come from. More of them show when it stands higher and when the shower is nearer its peak.",comment:"Under the picture of a meteor shower's night. Radiant: the astronomical term, explained by this sentence.")
                    if row.best != nil {
                        if still { Text("Drawn here: about \(MeteorFall.stillMinutes) minutes of meteors at the best moment.",comment:"Under a still picture of a meteor shower. The number is always 10.") }
                        else { Text("Drawn here: an hour of meteors at about the best moment's rate, in \(Int(60/MeteorFall.pace)) minutes.",comment:"Under a moving picture of a meteor shower. The number is always 3: one hour of real meteors is shown in three minutes.") }
                    }
                }.font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(Self.spoken(row))
            .accessibilityAddTraits(.isImage)
        }
    }
    private var picture:some View {
        TimelineView(.everyMinute) { timeline in
            SkyArcPicture(night:night,palette:palette,access:access,moonSize:(20*height/168).rounded(),now:row.isTonight ? SkyArc.nowMarker(at:DebugScenario.date ?? timeline.date,window:window) : nil,radiant:RadiantTrack(row)).equatable()
        }
        .overlay { if row.best != nil { meteors } }
        .frame(height:height)
        // Whole points, rounded down, as the sky arc measures itself.
        .onGeometryChange(for:Double.self) { $0.size.width.rounded(.down) } action:{ if abs($0-width)>=1 { width=$0 } }
        .clipShape(RoundedRectangle(cornerRadius:SkyArcInk.corner,style:.continuous))
        .accessibilityIgnoresInvertColors()
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onScrollVisibilityChange(threshold:0.05) { visible=$0 }
    }
    /// Over the picture, never part of it: the sky under them is drawn once.
    private var meteors:some View {
        let fall=MeteorFall(seed:"\(night.park.id)-\(row.shower.shower.code)",rate:row.shower.hourlyRate), track=RadiantTrack(row), window=window, park=night.park, ink=palette.ink
        return TimelineView(.animation(minimumInterval:Decoration.movingInterval,paused:Decoration.rests(still:still,covered:resting,offscreen:!visible || scenePhase == .background))) { timeline in
            let time=still ? nil : Decoration.time(timeline.date)
            Canvas { context,size in
                guard let best=track.best else { return }
                let plot=SkyArcPlot(size:size,window:window), from=plot.point(track,at:best,park:park)
                // Behind the ridge, whose crest stands 2 to 9 pt over the horizon line.
                context.clip(to:Path(CGRect(x:0,y:0,width:size.width,height:plot.horizon-6)))
                let falling=time.map { fall.falling(at:$0) } ?? fall.still().map { ($0,nil) }
                for (meteor,progress) in falling {
                    let streak=meteor.streak(from:from,in:CGSize(width:size.width,height:plot.horizon-6),progress:progress)
                    var path=Path(); path.move(to:streak.tail); path.addLine(to:streak.head)
                    context.stroke(path,with:.linearGradient(Gradient(colors:[ink.opacity(0),ink.opacity(streak.light)]),startPoint:streak.tail,endPoint:streak.head),style:StrokeStyle(lineWidth:1.6,lineCap:.round))
                    if progress != nil { context.fill(Path(ellipseIn:CGRect(x:streak.head.x-1.1,y:streak.head.y-1.1,width:2.2,height:2.2)),with:.color(ink.opacity(streak.light))) }
                }
            }
        }.allowsHitTesting(false)
    }
    /// Each line as the picture draws it.
    private var key:some View {
        let kinds=[LegendStroke.Kind.radiant,.moon]+(row.best == nil ? [] : [.best])+[.darkness]
        return ViewThatFits(in:.horizontal) {
            HStack(spacing:16) { ForEach(kinds,id:\.self) { item($0) }; Spacer(minLength:0) }
            Grid(alignment:.leading,horizontalSpacing:20,verticalSpacing:8) {
                GridRow { ForEach(kinds.prefix(2),id:\.self) { item($0) } }
                GridRow { ForEach(kinds.dropFirst(2),id:\.self) { item($0) } }
            }
            VStack(alignment:.leading,spacing:8) { ForEach(kinds,id:\.self) { item($0) } }
        }.font(.caption).foregroundStyle(palette.muted)
    }
    private func item(_ kind:LegendStroke.Kind)->some View {
        Label { Text(kind.title) } icon:{ LegendStroke(kind:kind,palette:palette,glow:access.glow) }
    }
    /// What the picture shows, for VoiceOver: whose night it is, the best moment and how high the radiant stands
    /// then, and the darkness and Moon the picture draws.
    static func spoken(_ row:ShowerPlan.Row,device:TimeZone = .current)->String {
        let height=Int((row.shower.radiantAltitude/5).rounded()*5)
        var parts=[row.shortSentence]
        if let best=row.bestMoment(device:device) {
            parts.append(best)
            parts.append(String(localized:"The radiant, the point the meteors seem to come from, then stands about \(height)° above the horizon.",comment:"VoiceOver, after the best time to watch a meteor shower. The value is an angle in degrees."))
        }
        return Phrase.sentences(parts+SkyArc.crossings(row.night,isTonight:row.isTonight))
    }
}
/// When and where the picture's meteors fall. The rate is the shower's own, an hour of it told in `60/pace`
/// minutes, so a shower of twenty an hour is as sparse here as it is out there. Seeded, so the same night falls the
/// same way each time, and unevenly within each interval, as real ones do.
struct MeteorFall {
    /// How many times faster than the sky: an hour in three minutes.
    static let pace=20.0
    /// How long one is seen, in seconds; its own time, not sped up.
    static let flight=0.8
    /// How much of the shower the still picture holds.
    static let stillMinutes=10
    let seed:String
    let rate:Int
    /// Seconds on screen between one meteor and the next, on average.
    var interval:Double { 3600/Self.pace/Double(max(1,rate)) }
    /// The one meteor of interval `n`: when it begins within it, and where it goes.
    func meteor(_ n:Int)->Meteor {
        var generator=SeededGenerator(seed:"\(seed)-\(n)")
        _=generator.next()
        func random()->Double { Double(generator.next()>>11)/Double(UInt64(1)<<53) }
        return Meteor(begins:(Double(n)+random())*interval,paths:(0..<Meteor.tries).map { _ in Meteor.Heading(angle:random()*2 * .pi,distance:random()) },brightness:0.55+0.45*random())
    }
    /// Those in flight at `time`, each with how far along it is (0…1).
    func falling(at time:Double)->[(Meteor,Double?)] {
        let last=Int((time/interval).rounded(.down)), first=Int(((time-Self.flight)/interval).rounded(.down))
        return (first...last).compactMap { n in
            let meteor=meteor(n), progress=(time-meteor.begins)/Self.flight
            return progress>=0 && progress<1 ? (meteor,progress) : nil
        }
    }
    /// `stillMinutes` of them, at least one: a rate too low for one in that time is not a shower Nyx plans for.
    func still()->[Meteor] { (0..<max(1,Int((Double(rate*Self.stillMinutes)/60).rounded()))).map(meteor) }
    struct Meteor {
        struct Heading { let angle:Double, distance:Double }
        struct Streak: Equatable { let tail:CGPoint, head:CGPoint, light:Double }
        /// Headings tried for one with room in the picture.
        static let tries=12
        let begins:Double
        let paths:[Heading]
        let brightness:Double
        /// Where it is: away from the radiant along its heading, short near it and longer farther out, as
        /// perspective draws a real one. `progress` nil is the whole track, for the still picture.
        func streak(from radiant:CGPoint,in sky:CGSize,progress:Double?)->Streak {
            // One that left the picture would be missed, and the picture would show fewer than it says: each starts
            // where its whole track fits, on the first heading with room for one, else toward the middle.
            let bounds=CGRect(origin:.zero,size:sky).insetBy(dx:2,dy:2), nearest=sky.height*0.12, farthest=sky.height*1.62
            func length(_ start:Double)->Double { start*1.6+16 }
            func room(_ angle:Double)->Double {
                let x=cos(angle), y=sin(angle)
                let across=x>0 ? (bounds.maxX-radiant.x)/x : x<0 ? (bounds.minX-radiant.x)/x : .infinity
                let down=y>0 ? (bounds.maxY-radiant.y)/y : y<0 ? (bounds.minY-radiant.y)/y : .infinity
                return min(across,down)
            }
            let heading=paths.first { room($0.angle)>=length(nearest) } ?? Heading(angle:atan2(sky.height/2-radiant.y,sky.width/2-radiant.x),distance:paths[0].distance)
            let last=max(nearest,min(farthest,(room(heading.angle)-16)/1.6)), start=nearest+(last-nearest)*heading.distance
            func at(_ d:Double)->CGPoint { CGPoint(x:radiant.x+cos(heading.angle)*d,y:radiant.y+sin(heading.angle)*d) }
            let a=at(start), b=at(length(start))
            func along(_ u:Double)->CGPoint { CGPoint(x:a.x+(b.x-a.x)*u,y:a.y+(b.y-a.y)*u) }
            guard let progress else { return Streak(tail:a,head:b,light:brightness) }
            // The head runs ahead of its fading trail, brightening then dying out.
            return Streak(tail:along(max(0,progress*1.7-0.7)),head:along(min(1,progress*1.7)),light:brightness*sin(.pi*progress))
        }
    }
}
private func previewRow(_ id:String,_ day:Double)->ShowerPlan.Row? {
    guard let park=try? ParkData.load().first(where:{ $0.id==id }) else { return nil }
    return NightPlanner(forecasts:[:]).nextShower(among:[park],now:Date(timeIntervalSince1970:day))?.rows.first
}
#Preview("The shower's night • Geminids") { if let row=previewRow("jotr",1_797_192_000) { ShowerSky(row:row).padding(24).background(.black).preferredColorScheme(.dark) } }
#Preview("The shower's night • Reduce Motion") { if let row=previewRow("jotr",1_797_192_000) { ShowerSky(row:row).environment(\.nyxReduceMotion,true).padding(24).background(.black).preferredColorScheme(.dark) } }
#Preview("The shower's night • Perseids, in the north") { if let row=previewRow("glac",1_817_928_000) { ShowerSky(row:row).padding(24).background(.black).preferredColorScheme(.dark) } }
#Preview("The shower's night • a park that closes at night") { if let row=previewRow("whsa",1_797_192_000) { ShowerSky(row:row).padding(24).background(.black).preferredColorScheme(.dark) } }
#Preview("The shower's night • night vision") {
    if let row=previewRow("jotr",1_797_192_000) { ShowerSky(row:row).padding(24).background(.black).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark) }
}
#Preview("The shower's night • AX5, wide") { if let row=previewRow("jotr",1_797_192_000) { ScrollView { ShowerSky(row:row).padding(24) }.frame(width:700).dynamicTypeSize(.accessibility5).background(.black).preferredColorScheme(.dark) } }
