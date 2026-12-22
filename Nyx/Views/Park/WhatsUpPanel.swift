import SwiftUI

/// Park detail's "What's up" card, by what the night is worth looking up for, in the order the
/// watch shows it too (`WhatsUp.layout`): the Milky Way's bright center, the planets (brightest
/// first), then a meteor shower of ten or more an hour, a partial eclipse and the night's
/// highlights. A total lunar eclipse the park can see leads, being rare. Weak showers, a
/// penumbral eclipse, one the park cannot see, a planet at its best and a solstice are a line each. Each row is a
/// glyph, a name, the figure to read at a glance and one plain sentence; VoiceOver reads each row
/// as those sentences.
struct WhatsUpPanel: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.parkInSheet) private var inSheet
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo:.headline) private var glyphSize=20.0
    let whatsUp: WhatsUp
    var isTonight=true
    /// The park this is about, so a notable shower's row opens the best places for it with this one marked
    /// (`ShowerPage`). Nil where the panel stands alone.
    var park:Park?=nil
    /// Aurora season, satellites, zodiacal light, the faintest stars, the core's light dome.
    var notes:[SkyNote]=[]
    /// The rest of the night's sky, past the first three blocks.
    @State private var showsMore=false
    /// The night's sky in the shared order, as blocks: the leading rows, the planets under one
    /// heading, then the rows after them.
    enum Block: Identifiable {
        case row(WhatsUp.Item)
        case planets
        var id:String { switch self { case .row(let item): item.id; case .planets: "planets" } }
    }
    /// How many blocks show before "More up tonight": the answer to "what is worth looking up for",
    /// at a glance. Everything else, in the same order, is one tap away.
    static let leading=3
    static func blocks(_ whatsUp:WhatsUp)->(shown:[Block],more:[Block]) {
        let layout=whatsUp.layout
        let all=layout.first.map(Block.row)+(whatsUp.planets.isEmpty ? [] : [.planets])+layout.after.map(Block.row)
        return (Array(all.prefix(leading)),Array(all.dropFirst(leading)))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Eyebrow(text:isTonight ? "What's up tonight" : "What's up this night")
            let layout=Self.layout(whatsUp), blocks=Self.blocks(whatsUp)
            ForEach(Array(blocks.shown.enumerated()),id:\.element.id) { index,block in
                if index>0 { Divider().overlay(palette.rule) }
                self.block(block)
            }
            let hidden=blocks.more.count+layout.mentions.count+notes.count
            if hidden>0 {
                Divider().overlay(palette.rule)
                DisclosureGroup(isExpanded:$showsMore) {
                    VStack(alignment:.leading,spacing:18) {
                        ForEach(Array(blocks.more.enumerated()),id:\.element.id) { index,block in
                            if index>0 { Divider().overlay(palette.rule) }
                            self.block(block)
                        }
                        if !blocks.more.isEmpty, !layout.mentions.isEmpty || !notes.isEmpty { Divider().overlay(palette.rule) }
                        if !layout.mentions.isEmpty {
                            VStack(alignment:.leading,spacing:10) { ForEach(layout.mentions) { item in mention(item) } }
                        }
                        if !notes.isEmpty {
                            if !layout.mentions.isEmpty { Divider().overlay(palette.rule) }
                            VStack(alignment:.leading,spacing:10) {
                                ForEach(notes) { note in
                                    Label { Text(note.text).fixedSize(horizontal:false,vertical:true) } icon:{
                                        if !typeSize.isAccessibilitySize { Image(systemName:note.symbol).foregroundStyle(palette.ink).frame(width:glyphSize).accessibilityHidden(true) }
                                    }
                                    .font(.subheadline).foregroundStyle(palette.muted)
                                }
                            }
                        }
                    }.padding(.top,14)
                } label:{
                    Text(isTonight ? "More up tonight (\(hidden))" : "More up this night (\(hidden))").font(.subheadline)
                        .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }
                .tint(palette.ink)
            }
            VStack(alignment:.leading,spacing:0) {
                NavigationLink { EssayView(essay:.milkyway) } label:{ Label("Finding the Milky Way",systemImage:"sparkle").font(.subheadline).frame(minHeight:44,alignment:.leading).contentShape(Rectangle()) }
                if whatsUp.shower != nil {
                    NavigationLink { EssayView(essay:.meteors) } label:{
                        Label { Text("Watching a meteor shower") } icon:{ SkyGlyph(.meteors,color:palette.ink).frame(width:glyphSize*0.8) }.font(.subheadline)
                            .frame(minHeight:44,alignment:.leading).contentShape(Rectangle())
                    }
                }
            }.padding(.top,2)
            Text("Worked out on this iPhone for this park. Planets are placed within about a degree; times can be a few minutes off where hills block the horizon.")
                .font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        }
    }
    @ViewBuilder private func block(_ block:Block)->some View {
        switch block {
        case .row(let item): row(item)
        case .planets: planets
        }
    }
    /// One glyph column, so every row's text starts on the same line.
    /// No kind keeps the column empty: the planets carry their own discs, so their heading needs no glyph.
    private func glyphed<Content:View>(_ kind:SkyGlyph.Kind?,color:Color,@ViewBuilder content:()->Content)->some View {
        HStack(alignment:.top,spacing:14) {
            if !typeSize.isAccessibilitySize {
                if let kind { SkyGlyph(kind,color:color).frame(width:glyphSize,height:glyphSize).padding(.top,1) } else { Color.clear.frame(width:glyphSize,height:1) }
            }
            VStack(alignment:.leading,spacing:5) { content() }
        }
    }
    /// Events get the larger figure. Words and times are starlight; only a glyph of light in the sky (the
    /// Moon, the core, a meteor) is amber, so the score keeps amber's one job beside it.
    @ViewBuilder private func row(_ item:WhatsUp.Item)->some View {
        if item.kind == .meteors, let park, let shower=whatsUp.events.shower, Self.isComing(shower,now:model.present) {
            // The next shower's own page where it is the next one; else a page about this shower.
            let next=model.showerInReach()?.plan.shower.code == shower.shower.code
            NavigationLink { ShowerPage(only:next ? nil : shower.shower.code,from:park).environment(\.parkInSheet,inSheet) } label:{
                itemBody(item,opens:true).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).hoverEffect(.highlight)
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(item.spoken+(Self.gloss(whatsUp,item:item).map { " "+$0 } ?? ""))
            .accessibilityInputLabels([Text(item.title)])
            .accessibilityHint(ShowerRowLink.hint)
            .accessibilityAddTraits(.isButton)
            // Which shower is next is known before the row is tapped, so the page opens as the one Plan and Tonight open.
            .task(id:model.rankingKey) { await model.prepareShower() }
        } else {
            itemBody(item)
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(item.spoken+(Self.gloss(whatsUp,item:item).map { " "+$0 } ?? ""))
        }
    }
    /// Whether a night's shower is a return still worth planning for, so its row opens a page about that very return: a
    /// notable one whose peak, and the night after, are not over. A night late in the Perseids never opens next year's.
    static func isComing(_ shower:SkyAlmanac.ShowerNight,now:Date)->Bool {
        ShowerPlanner.returns(at:now).contains { $0.shower.code==shower.shower.code && abs($0.peak.timeIntervalSince(shower.peak))<86_400 }
    }
    /// `opens`: the row is a link, marked beside its title so its figure stays in the column the other rows keep.
    private func itemBody(_ item:WhatsUp.Item,opens:Bool=false)->some View {
        let event=[.meteors,.eclipse,.aurora,.pairing].contains(item.kind), kind=SkyGlyph.Kind(item.kind)
        return glyphed(kind,color:kind.isLight ? palette.accent : palette.ink) {
            ViewThatFits(in:.horizontal) {
                HStack(alignment:.firstTextBaseline,spacing:8) { heading(item,event:event,opens:opens).layoutPriority(1); Spacer(minLength:8); figure(item,event:event) }
                VStack(alignment:.leading,spacing:4) { heading(item,event:event,opens:opens); figure(item,event:event) }
            }
            Text(item.detail).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            if let gloss=Self.gloss(whatsUp,item:item) { Text(gloss).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
            if let footnote=item.footnote { Text(footnote).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true).padding(.top,2) }
        }
    }
    /// A quieter thing in the sky, in one line: "October Draconids · about 2 an hour".
    private func mention(_ item:WhatsUp.Item)->some View {
        HStack(alignment:.firstTextBaseline,spacing:10) {
            if !typeSize.isAccessibilitySize { SkyGlyph(SkyGlyph.Kind(item.kind),color:palette.muted).frame(width:glyphSize*0.7,height:glyphSize*0.7) }
            Text(Self.mentionLine(item,gloss:Self.gloss(whatsUp,item:item)))
                .font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(item.spoken+(Self.gloss(whatsUp,item:item).map { " "+$0 } ?? ""))
        // Text to read, not a control: one line tall, it would otherwise be taken for a too-small target.
        .accessibilityAddTraits(.isStaticText)
    }
    /// The shared rule (`WhatsUp.layout`), as the watch page uses it.
    static func layout(_ whatsUp:WhatsUp)->WhatsUp.Layout { whatsUp.layout }
    static let showerRow=WhatsUp.showerRow
    /// One plain line for the eclipse words a newcomer may not know.
    /// "October Draconids · about 2 an hour", then the gloss as a sentence of its own ("…。" in Japanese).
    static func mentionLine(_ item:WhatsUp.Item,gloss:String?,language:String = Sentences.language)->String {
        let line=[item.title,item.value ?? item.note].compactMap { $0 }.joined(separator:" · ")
        guard let gloss else { return line }
        return Sentences.join([Sentences.end(line,language:language),gloss],language:language)
    }
    static func gloss(_ whatsUp:WhatsUp,item:WhatsUp.Item)->String? {
        guard item.kind == .eclipse, let night=whatsUp.events.eclipse, night.visible != nil else { return nil }
        switch night.eclipse.type {
        case "total": return String(localized:"Totality: the whole Moon in Earth's shadow, often a deep red.")
        case "partial": return String(localized:"Partial: part of the Moon in Earth's darkest shadow.")
        default: return String(localized:"Penumbral: the Moon dims slightly; easy to miss.")
        }
    }
    /// The planets under one heading, brightest first: a name, a word for brightness, one sentence.
    private var planets:some View {
        glyphed(nil,color:palette.ink) {
            Text("Planets").font(.system(.body,design:.serif)).foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader)
            ForEach(whatsUp.planets) { planet in
                VStack(alignment:.leading,spacing:2) {
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        if !typeSize.isAccessibilitySize { PlanetGlyph(id:planet.id).frame(width:glyphSize*0.8,height:glyphSize*0.8).alignmentGuide(.firstTextBaseline) { $0[.bottom]-2 } }
                        Text(planet.title).font(.system(.body,design:.serif)).foregroundStyle(palette.ink)
                        if let note=planet.note { Text(note).font(.caption).foregroundStyle(palette.muted) }
                    }
                    Text(planet.detail).font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                }
                .padding(.top,6)
                .accessibilityElement(children:.ignore).accessibilityLabel(planet.spoken)
            }
        }
    }
    private func heading(_ item:WhatsUp.Item,event:Bool,opens:Bool)->some View {
        VStack(alignment:.leading,spacing:2) {
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(item.title).font(.system(event ? .headline : .body,design:.serif)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                if opens { Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted).accessibilityHidden(true) }
            }
            if let note=item.note { Text(note).font(.caption).foregroundStyle(event ? palette.ink : palette.muted) }
        }
    }
    @ViewBuilder private func figure(_ item:WhatsUp.Item,event:Bool)->some View {
        if let value=item.value {
            Text(value).font(.system(event ? .title3 : .body,design:.serif)).monospacedDigit()
                .foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
        }
    }
}
#Preview("Geminids at Joshua Tree") {
    let m=PlanModel()
    if let p=m.park("jotr") { NavigationStack { ScrollView { Panel { WhatsUpPanel(whatsUp:m.whatsUp(m.night(p,on:Date(timeIntervalSince1970:1797192000)))) }.padding() } }.environment(m).background(.black).preferredColorScheme(.dark) }
}
#Preview("Geminids, opening the shower's page") {
    let m=PlanModel()
    if let p=m.park("jotr") { NavigationStack { ScrollView { Panel { WhatsUpPanel(whatsUp:m.whatsUp(m.night(p,on:Date(timeIntervalSince1970:1_828_728_000))),isTonight:false,park:p) }.padding() } }.environment(m).background(.black).preferredColorScheme(.dark) }
}
#Preview("Eclipse at Everglades • AX5") {
    let m=PlanModel()
    if let p=m.park("ever") { NavigationStack { ScrollView { Panel { WhatsUpPanel(whatsUp:m.whatsUp(m.night(p,on:Date(timeIntervalSince1970:1877112000))),isTonight:false) }.padding() } }.environment(m).dynamicTypeSize(.accessibility5).background(.black).preferredColorScheme(.dark) }
}
#Preview("Alaska") {
    let m=PlanModel()
    if let p=m.park("dena") { NavigationStack { ScrollView { Panel { WhatsUpPanel(whatsUp:m.whatsUp(m.night(p)),notes:m.skyNotes(m.night(p))) }.padding() } }.environment(m).background(.black).preferredColorScheme(.dark) }
}
