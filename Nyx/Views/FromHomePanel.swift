import SwiftUI

/// "From home tonight", at the foot of Tonight: for anyone who cannot travel to a park tonight
/// (no car, no accessible transport, a long day), the sky over their own starting point. The
/// Moon, true darkness, an eclipse or a shower worth stepping out for, and the planets, worked out
/// on this device. Nothing is fetched for it, so the person's coordinates never leave the phone.
struct FromHomePanel: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.headline) private var glyphSize=20.0
    let origin: HomeSky.Origin
    let now: Date
    /// The darkest place in reach, for "With the lights out" at the foot (`LightsOutFigure`).
    var lightsOut: LightsOut.Target?=nil
    @State private var sky: HomeSky?
    @State private var showsPlanets=false
    var body: some View {
        Panel { VStack(alignment:.leading,spacing:16) {
            Eyebrow(text:"From \(origin.name) tonight")
            Text("Not heading to a park tonight? This is the sky over your starting point.")
                .font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            if let sky {
                rows(sky)
                notes(sky)
                if let lightsOut {
                    Divider().overlay(palette.line)
                    LightsOutFigure(target:lightsOut,origin:origin.name,fromDevice:origin.source == .device)
                }
            } else {
                ProgressView().frame(maxWidth:.infinity,minHeight:60).accessibilityLabel("Working out tonight's sky")
            }
        } }
        .accessibilityElement(children:.contain).accessibilityIdentifier("fromHome")
        // Worked out off the main thread, once per place and night.
        .task(id:key) {
            let origin=origin, now=now
            let computed=await Task.detached(priority:.userInitiated) { HomeSky(origin:origin,now:now) }.value
            if !Task.isCancelled { sky=computed }
        }
    }
    /// True when the starting point is the park the answer above already shows.
    nonisolated static func repeats(_ origin:HomeSky.Origin,hero:Park?)->Bool {
        origin.source == .park && hero != nil && origin.park?.id == hero?.id
    }
    private var key:String { "\(origin.name)|\(origin.latitude)|\(origin.longitude)|\(Int(now.timeIntervalSince1970/3600))" }
    @ViewBuilder private func rows(_ sky:HomeSky)->some View {
        VStack(alignment:.leading,spacing:14) {
            row(title:Text("Moon"),value:sky.moonPhase,detail:sky.moonTimes) {
                // The app's own Moon, lit on the right side for this sky (turned for the southern one).
                MoonDisc(illumination:sky.sky.moon.illumination,waxing:sky.sky.moon.waxing,southern:origin.latitude<0)
                    .accessibilityIgnoresInvertColors()
            }
            Divider().overlay(palette.line)
            row(title:Text("True darkness"),value:sky.hasDarkness ? sky.darkness : String(localized:"None tonight"),detail:sky.hasDarkness ? sky.moonlightLine : sky.darkness) {
                Image(systemName:"moon.stars").resizable().scaledToFit().foregroundStyle(palette.ink)
            }
            // What the bundled world grids hold for this point (none for a park, nothing without them).
            if let title=sky.usualCloudsTitle, let line=sky.usualCloudsLine {
                Divider().overlay(palette.line)
                row(title:Text(title),value:nil,detail:line) {
                    Image(systemName:"cloud.moon").resizable().scaledToFit().foregroundStyle(palette.ink)
                }
            }
            if let skyClass=sky.skyClass, let line=sky.skyLine {
                Divider().overlay(palette.line)
                row(title:Text("Sky brightness"),value:skyClass,detail:line) {
                    Image(systemName:"light.max").resizable().scaledToFit().foregroundStyle(palette.ink)
                }
            }
            ForEach([sky.eclipse,sky.shower].compactMap { $0 }) { item in
                Divider().overlay(palette.line)
                row(title:Text(item.title),value:item.value,detail:item.detail,spoken:item.spoken) {
                    // Amber for light in the sky (an eclipsed Moon, a meteor); the facts' glyphs above are starlight.
                    SkyGlyph(SkyGlyph.Kind(item.kind),color:palette.accent)
                }
            }
            Divider().overlay(palette.line)
            if sky.planets.isEmpty {
                row(title:Text("Planets"),value:nil,detail:String(localized:"No bright planets up in true darkness tonight.")) {
                    SkyGlyph(.planet,color:palette.muted)
                }
            } else if sky.planets.count==1 {
                planetRows(sky.planets)
            } else {
                // Which planets, at a glance; when and where each one rises behind a disclosure, as in
                // What's up on a park's page (DECISIONS "Density rule"). Four planets were twelve lines.
                DisclosureGroup(isExpanded:$showsPlanets) {
                    planetRows(sky.planets).padding(.top,14)
                } label:{
                    row(title:Text("Planets"),value:nil,detail:sky.planets.map(\.title).formatted(.list(type:.and))) {
                        SkyGlyph(.planet,color:palette.accent)
                    }
                    // A disclosure label centres wrapped lines; the rows around it read from the leading edge.
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }
                .tint(palette.ink)
            }
        }
    }
    private func planetRows(_ planets:[WhatsUp.Item])->some View {
        VStack(alignment:.leading,spacing:14) {
            ForEach(planets) { planet in
                // The sentence already gives the time ("Rises at 1:39 AM in the east…"): no figure beside the name.
                row(title:Text([planet.title,planet.note].compactMap { $0 }.joined(separator:" · ")),value:nil,detail:planet.detail,spoken:planet.spoken) {
                    PlanetGlyph(id:planet.id)
                }
            }
        }
    }
    private func row<Glyph:View>(title:Text,value:String?,detail:String?,spoken:String?=nil,@ViewBuilder glyph:()->Glyph)->some View {
        HStack(alignment:.top,spacing:14) {
            if !typeSize.isAccessibilitySize { glyph().frame(width:glyphSize,height:glyphSize).padding(.top,1).accessibilityHidden(true) }
            VStack(alignment:.leading,spacing:4) {
                // One line when the title and value fit side by side at their natural widths, the value
                // under the title when they do not (a long name, a larger size, Spanish). A layout rather
                // than `ViewThatFits`, so only the texts on screen are in the tree and none reads as clipped.
                TitleValueLayout {
                    title.font(.system(.body,design:.serif)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                    if let value { Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                }
                if let detail { Text(detail).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
            }
        }
        .accessibilityElement(children:.combine)
        .modifier(SpokenOverride(text:spoken))
    }
    @ViewBuilder private func notes(_ sky:HomeSky)->some View {
        VStack(alignment:.leading,spacing:6) {
            // A park as the starting point has its own forecast on its page; a town or this device has none.
            if origin.source != .park { Text("Check your local forecast for clouds. Nyx asks for none here, so your location stays on this device.") }
            if origin.source != .park, sky.light == .assumed {
                Text("Nyx has no light map for homes. Streetlights hide faint stars; the Moon, the planets and the brightest stars still show.")
            }
            Text("Times in \(sky.place.timeZoneName)")
        }
        .font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
    }
}
/// A title and its value: on one line, baselines aligned and the value trailing, when both fit at
/// their natural widths; otherwise the value goes under the title, both leading and free to wrap.
struct TitleValueLayout: Layout {
    var spacing:CGFloat=8
    var stackedSpacing:CGFloat=3
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        frames(in:proposal.width,subviews:subviews).size
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let laid=frames(in:bounds.width,subviews:subviews)
        for (subview,frame) in zip(subviews,laid.frames) {
            subview.place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),proposal:ProposedViewSize(frame.size))
        }
    }
    /// Each subview's frame and the size they take together, for a width (nil: as wide as they like).
    private func frames(in width:CGFloat?,subviews:Subviews)->(frames:[CGRect],size:CGSize) {
        let ideals=subviews.map { $0.sizeThatFits(.unspecified) }
        let natural=ideals.reduce(0) { $0+$1.width }+spacing*CGFloat(max(subviews.count-1,0))
        let available=width ?? natural
        if subviews.count==2, natural<=available+0.5 {
            let baselines=subviews.map { $0.dimensions(in:.unspecified)[VerticalAlignment.firstTextBaseline] }
            let ascent=baselines.max() ?? 0
            let title=CGRect(x:0,y:ascent-baselines[0],width:ideals[0].width,height:ideals[0].height)
            let value=CGRect(x:available-ideals[1].width,y:ascent-baselines[1],width:ideals[1].width,height:ideals[1].height)
            return ([title,value],CGSize(width:available,height:max(title.maxY,value.maxY)))
        }
        var y:CGFloat=0, widest:CGFloat=0, laid:[CGRect]=[]
        for (index,subview) in subviews.enumerated() {
            if index>0 { y+=stackedSpacing }
            let size=subview.sizeThatFits(ProposedViewSize(width:width,height:nil))
            laid.append(CGRect(x:0,y:y,width:size.width,height:size.height))
            y+=size.height; widest=max(widest,size.width)
        }
        return (laid,CGSize(width:width ?? widest,height:y))
    }
}
/// Gives a combined row the item's own spoken sentence, which reads ranges as "from … to …".
private struct SpokenOverride: ViewModifier {
    let text: String?
    func body(content:Content)->some View {
        if let text { content.accessibilityLabel(Text(text)) } else { content }
    }
}

#Preview("From Chicago") { if let place=StartingPlaces.named("Chicago, IL"), let origin=HomeSky.origin(location:nil,place:place,park:nil) { ScrollView { FromHomePanel(origin:origin,now:.now).padding() }.background(.black).preferredColorScheme(.dark) } }
#Preview("Geminids • AX5") { if let place=StartingPlaces.named("Denver"), let origin=HomeSky.origin(location:nil,place:place,park:nil) { ScrollView { FromHomePanel(origin:origin,now:Date(timeIntervalSince1970:1797195600)).padding() }.background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) } }
#Preview("Midnight sun • night vision") { if let park=try? ParkData.load().first(where:{ $0.id=="gaar" }), let origin=HomeSky.origin(location:nil,place:nil,park:park) { ScrollView { FromHomePanel(origin:origin,now:Date(timeIntervalSince1970:1782086400)).padding() }.background(.black).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark) } }
#Preview("Spanish • XXXL (values under titles)") { if let place=StartingPlaces.named("Chicago, IL"), let origin=HomeSky.origin(location:nil,place:place,park:nil) { ScrollView { FromHomePanel(origin:origin,now:.now).padding() }.background(.black).environment(\.locale,Locale(identifier:"es_MX")).dynamicTypeSize(.xxxLarge).preferredColorScheme(.dark) } }
