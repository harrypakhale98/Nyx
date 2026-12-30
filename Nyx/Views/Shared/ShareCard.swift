import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// The night as artwork to share, led by the night itself: the park's real sky, the Moon as it
/// will look (or, at new Moon, a hairline circle with "New moon" in words, never a dark disc), the score as a light serif numeral with its
/// band, the forecast models' range when they disagree, any closure the park has (as beside every
/// other score: a long drive to a closed road is the worst outcome Nyx can cause) or, where none stands, its danger alert, then the park, the date, one line on why
/// the night is good and what the clouds rest on. A small wordmark at the foot. Two shapes in one
/// layout: a card (4:5-ish, for messages) and a 9:16 story. The words travel with the image as its
/// message, so a VoiceOver recipient hears the night, not "image".
struct ShareCard:View {
    enum Format: String, CaseIterable, Identifiable {
        case card, story
        var id: String { rawValue }
        var size: CGSize { self == .card ? CGSize(width:420,height:580) : CGSize(width:405,height:720) }
    }
    @Environment(\.nyx) private var palette
    let night:Night
    var shape:Format = .card
    /// One reason to go, from What's up; nil leaves the line out.
    var why:String?=nil
    /// The forecast models' range (`CelestialGauge.modelRange`: full forecast, models apart, more
    /// than 4 points), so a shared number is never more certain than the app; nil leaves it out.
    var range:ClosedRange<Int>?=nil
    /// The park's closure (`PlanModel.closure`), said on the card and first in its words; nil leaves it out.
    var closure:String?=nil
    /// Where none stands, its danger alert (`PlanModel.danger`), in the closure's place on the card and in its words.
    var danger:String?=nil
    /// What the card says about getting in, every line in order; a blank headline is no line.
    private var access:[AccessLine] { AccessLine.lines(night.park,closure:closure,danger:danger) }
    nonisolated static let numeralSize=120.0
    /// The Moon is drawn from 5% lit; thinner (`MoonPhase.negligible`), a 120 pt disc would read as a dark
    /// hole, so the date line names the Moon in words instead.
    private var drawsMoon:Bool { !night.sky.moon.negligible }
    var body:some View {
        ZStack {
            NightBackground(seed:night.park.id,score:night.score.value,park:night.park,night:night.id)
            // Exported art has no accessibility settings to lean on: the sky is veiled behind the
            // words, so no star ever sits beside a letter like stray punctuation.
            RadialGradient(colors:[.black.opacity(0.6),.black.opacity(0.35),.clear],center:UnitPoint(x:0.5,y:0.55),startRadius:0,endRadius:shape.size.height*0.6)
            // The Moon gives way before the words do: a long park name, the models' range and a
            // wrapped line (Spanish runs longer) shrink it, so the wordmark never leaves the frame.
            ViewThatFits(in:.vertical) {
                ForEach(Self.moonSides(shape),id:\.self) { side in column(moon:side) }
            }
            .padding(.horizontal,28).padding(.top,shape == .story ? 40 : 30).padding(.bottom,shape == .story ? 30 : 22)
        }.frame(width:shape.size.width,height:shape.size.height)
            // ImageRenderer does not inherit the window's dark scheme; every color here is explicit.
            .environment(\.colorScheme,.dark)
            // This is fixed-size exported artwork, with a complete spoken alternative.
            .dynamicTypeSize(.large).accessibilityElement(children:.ignore).accessibilityLabel(summary)
    }
    /// The Moon's sizes, largest first: 120 pt on the card (132 on the story), then smaller as the words need room.
    nonisolated static func moonSides(_ shape:Format)->[Double] { shape == .story ? [132,108,88] : [120,100,80] }
    private func column(moon side:Double)->some View {
        VStack(spacing:0) {
            Spacer(minLength:0)
            if drawsMoon {
                // Fixed frames throughout: ImageRenderer proposes no size.
                MoonView(geometry:AstronomyEngine().moon(for:night).geometry)
                    .frame(width:side,height:side)
                    .padding(.bottom,shape == .story ? 18 : 6)
            } else if night.sky.moon.isNew {
                // The new Moon as the almanac draws it: a hairline circle where the Moon would be, not
                // a dark disc and not a lit one (it is up by day, beside the Sun). "New moon" stays in words.
                Circle().strokeBorder(palette.ink.opacity(0.4),lineWidth:1)
                    .frame(width:side,height:side)
                    .padding(.bottom,shape == .story ? 18 : 6)
            }
            VStack(spacing:0) {
                score
                if let range {
                    Text(Self.rangeLine(range)).font(.caption).monospacedDigit().foregroundStyle(palette.muted).padding(.top,6)
                }
                // Right under the score, as on the park's page; held to three lines so the art keeps its frame
                // (the words that travel with it carry the whole headline).
                if !access.isEmpty { AccessLabels(lines:access,centered:true,named:true).lineLimit(3).padding(.top,10) }
                VStack(spacing:6) {
                    Text(night.park.shortName).font(.system(.title,design:.serif)).foregroundStyle(palette.ink)
                    Text(dateLine).font(.subheadline).foregroundStyle(palette.ink)
                    if let why { Text(why).font(.system(.callout,design:.serif)).foregroundStyle(palette.ink).padding(.top,6) }
                    Text(basis).font(.caption).foregroundStyle(palette.muted).padding(.top,2)
                }
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                .padding(.top,shape == .story ? 28 : 16)
            }
            .padding(.horizontal,22).padding(.vertical,22)
            // Night itself right behind the words: the stars stop short of every letter.
            .background { RoundedRectangle(cornerRadius:48).fill(.black).blur(radius:20) }
            Spacer(minLength:0)
            Text("NYX").font(.caption2.weight(.medium)).tracking(6).foregroundStyle(palette.muted).padding(.leading,6).padding(.top,12)
        }
    }
    /// The numeral, light and tightly set as on the gauge, with "/100" hung off its right side so
    /// the number itself stays centred; the band word under it.
    private var score:some View {
        VStack(spacing:0) {
            Text(night.score.value,format:.number)
                .font(.system(size:Self.numeralSize,weight:.light,design:.serif)).tracking(-Self.numeralSize*0.02)
                .foregroundStyle(palette.accent).lineLimit(1).fixedSize()
                .overlay(alignment:Alignment(horizontal:.trailing,vertical:.lastTextBaseline)) {
                    Text(verbatim:"/100").font(.system(.title3,design:.serif)).foregroundStyle(palette.muted).fixedSize()
                        .alignmentGuide(.trailing) { $0[.leading]-6 }
                }
                // Trims the numeral's tall line box, so the band sits close under the digits.
                .padding(.vertical,-12)
            Text(night.score.band.label).font(.system(.title3,design:.serif)).foregroundStyle(palette.ink)
        }
    }
    /// "Thu, Oct 8", or with the Moon in words when it is not drawn: "Thu, Oct 8 · New moon", and
    /// "Thu, Oct 8 · Moon 3% lit" for a thin crescent the app itself names a crescent.
    var dateLine:String {
        let day=night.park.dayLabel(night.id)
        guard !drawsMoon else { return day }
        if night.sky.moon.isNew { return String(localized:"\(day) · New moon") }
        return String(localized:"\(day) · Moon \(night.sky.moon.litText)")
    }
    /// "Forecast models: 70–84"
    nonisolated static func rangeLine(_ range:ClosedRange<Int>)->String {
        String(localized:"Score range across forecast models: \(range.lowerBound)–\(range.upperBound)")
    }
    /// "Closure alert: Keys View Road closed. Joshua Tree, Fri, Oct 9, darkness score 94 out of 100. Pristine. Forecast models: 88 to 96.
    /// Waxing crescent, 12% lit. Moon-free all night. Cloud forecast included…"
    var summary:String { ClosureLine.first(details,park:night.park,closure:closure,danger:danger) }
    private var details:String {
        var parts=[String(localized:"\(night.park.shortName), \(night.park.dayLabel(night.id)), darkness score \(night.score.value) out of 100. \(night.score.band.label).")]
        if let range { parts.append(String(localized:"Score range across forecast models: \(range.lowerBound) to \(range.upperBound).")) }
        parts.append(Sentences.end(moonPhrase))
        if let why { parts.append(Sentences.end(why)) }
        parts.append(Sentences.end(basis))
        return Sentences.join(parts)
    }
    /// The Moon as the card shows it: its phase and how much is lit, or in words when not drawn.
    private var moonPhrase:String {
        if drawsMoon { return String(localized:"\(night.sky.moon.name), \(night.sky.moon.litText)") }
        if night.sky.moon.isNew { return String(localized:"New moon") }
        return String(localized:"Moon \(night.sky.moon.litText)")
    }
    /// What travels beside the image: the summary, then where it came from (no link if the app ID is unset).
    var message:String { Sentences.join([summary,String(localized:"Planned with Nyx.")])+(SupportLink.storePage.map { " "+$0.absoluteString } ?? "") }
    /// What the score rests on, in the words every surface uses (`Night.basisLine`), then smoke or
    /// haze when it holds the score down.
    var basis:String {
        ([night.basisLine ?? String(localized:"Cloud forecast included")]+[night.smokeLabel].compactMap { $0 }).joined(separator:" · ")
    }
    /// The night's one reason, in a few words: the Moon gone through true darkness, else the
    /// Milky Way's core and its hours, else a Moon too thin to matter, else how much of true darkness is
    /// Moon-free: the Moon by the one rule every surface follows (`SkyConditions.moonInDarkness`). A core up only
    /// under the Moon, or clear of it only briefly, is said in Tonight's own words ("Milky Way core
    /// only briefly, under the Moon", `NightVerdict.coreSentence`), never as bare hours that read as a promise.
    static func why(night:Night,core:WhatsUp.Item?,coreNight:SkyAlmanac.CoreNight?=nil)->String? {
        let moon=night.sky.moonInDarkness
        guard moon != .noDarkness else { return nil }
        if moon == .allFree { return String(localized:"Moon-free through all of true darkness") }
        if let core, core.timed, let value=core.value {
            if let coreNight, coreNight.moonFree.map({ $0.duration<NightVerdict.briefCore }) ?? true,
               let line=NightVerdict.coreSentence(coreNight,sky:night.sky,park:night.park)?.text {
                // A line on the card, as the card's other reasons are: without the sentence's full stop.
                return line.hasSuffix(".") ? String(line.dropLast()) : line
            }
            return String(localized:"Milky Way core \(value)")
        }
        switch moon {
        // In the glance words: a card's reason takes no full stop.
        case .negligible: return night.sky.moonShort(park:night.park)
        case .setsAt,.risesAt,.partial:
            let free=night.sky.moonDownPercent
            return free>=25 ? String(localized:"Moon-free for \(free)% of true darkness") : nil
        case .noDarkness,.allFree,.allUp: return nil
        }
    }
}
/// The card or story as something to share, drawn only when the share sheet asks for it (its
/// preview, then the image itself), never while nights are being scrubbed. The last few drawings
/// are kept, so the preview and the image are drawn once.
///
/// The exported image (`palette` nil) is always drawn in starlight: it goes to someone in daylight,
/// whose screen has no night vision to honour. The share sheet's own preview is drawn in the app's
/// palette (red in night vision), so a night-adapted eye never meets a full-colour flash inside Nyx.
nonisolated struct ShareArtwork: Transferable {
    let night: Night
    let shape: ShareCard.Format
    let why: String?
    let range: ClosedRange<Int>?
    /// Nil for the exported image; the app's palette for the share sheet's preview.
    let palette: NyxPalette?
    let scale: CGFloat
    /// The park's closure, on the card and first in its words; where none stands, its danger alert.
    var closure: String?=nil
    var danger: String?=nil
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType:.png) { artwork in try await artwork.png() }
    }
    private enum Failure: Error { case notDrawn }
    @MainActor private static var drawn: [String:Data]=[:]
    /// Everything the drawing depends on: the night's score and its forecast basis (the caption),
    /// the Moon's light (the disc or the words), the shape, the words, the models' range, any closure or danger alert, and
    /// for a preview the palette's red and contrast.
    @MainActor var key: String {
        let look=palette.map { ["preview",String($0.nightVision),String($0.highContrast),String($0.brighterRed)] } ?? ["export"]
        return ([night.park.id,night.id.description,String(night.score.value),String(describing:night.basis),String(night.beyondForecast),night.smokeLabel ?? "",String(night.sky.moon.percentLit),String(describing:shape),
                 why ?? "",range.map { "\($0.lowerBound)-\($0.upperBound)" } ?? "",closure ?? "",danger ?? "",String(Double(scale))]+look).joined(separator:"|")
    }
    @MainActor func png() throws -> Data {
        try Self.png(key:key) { image().flatMap { $0.size.width>0 && $0.size.height>0 ? $0.pngData() : nil } }
    }
    /// The drawing kept for `key`, else a new one. Under heavy load the renderer can hand back
    /// nothing, so a failed draw is tried again, twice, each time with a fresh renderer (`image()`).
    /// Only a drawing is kept: a failure is never shared again for the rest of the session.
    @MainActor static func png(key:String,draw:() -> Data?) throws -> Data {
        if let data=drawn[key] { return data }
        for _ in 0..<3 {
            guard let data=draw() else { continue }
            if drawn.count>=4 { drawn.removeAll() }
            drawn[key]=data
            return data
        }
        throw Failure.notDrawn
    }
    /// The card as drawn: still and dark; starlight when exported, the app's palette as a preview.
    @MainActor func image() -> UIImage? {
        let look=palette ?? NyxPalette(nightVision:false,highContrast:false)
        let card=ShareCard(night:night,shape:shape,why:why,range:range,closure:closure,danger:danger).environment(\.nyx,look).environment(\.nyxReduceMotion,true).preferredColorScheme(.dark)
        let renderer=ImageRenderer(content:card.modifier(NightVisionFilter(enabled:look.nightVision,red:look.red))); renderer.scale=max(2,scale)
        return renderer.uiImage
    }
}
/// The share button in the park's toolbar: a menu of the card and the 9:16 story, each sent with
/// its words. The image is drawn for the night shown when a share is chosen, so it always matches.
struct ShareNightMenu:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let night:Night
    private var why:String? { let up=model.whatsUp(night); return ShareCard.why(night:night,core:up.core,coreNight:up.coreNight) }
    var body:some View {
        let why=why, range=CelestialGauge.modelRange(model.outlook(night),basis:night.basis), closure=model.closure(night.park), danger=model.danger(night.park)
        let card=ShareCard(night:night,why:why,range:range,closure:closure,danger:danger)
        Menu {
            ForEach(ShareCard.Format.allCases) { shape in
                let artwork=ShareArtwork(night:night,shape:shape,why:why,range:range,palette:nil,scale:displayScale,closure:closure,danger:danger)
                let preview=ShareArtwork(night:night,shape:shape,why:why,range:range,palette:palette,scale:displayScale,closure:closure,danger:danger)
                ShareLink(item:artwork,message:Text(card.message),preview:SharePreview(String(localized:"\(night.score.value) out of 100 at \(night.park.shortName)"),image:preview)) {
                    Label(shape == .card ? String(localized:"Share as a card") : String(localized:"Share as a story (9:16)"),systemImage:shape == .card ? "rectangle.portrait" : "rectangle.portrait.fill")
                }
                .accessibilityHint(ShareCard.hint(palette))
            }
        } label:{ Label("Share this night",systemImage:"square.and.arrow.up") }
        .accessibilityLabel("Share this night")
        .accessibilityValue(card.summary)
        .accessibilityHint(ShareCard.hint(palette))
        .accessibilityInputLabels([Text("Share"),Text("Share this night")])
    }
}
/// The bordered share button, for sheets (the score breakdown) where there is no toolbar menu.
struct ShareCardButton:View {
    @Environment(\.nyx) private var palette
    @Environment(PlanModel.self) private var model
    let night:Night
    @Environment(\.displayScale) private var displayScale
    private var why:String? { let up=model.whatsUp(night); return ShareCard.why(night:night,core:up.core,coreNight:up.coreNight) }
    var body:some View {
        let why=why, range=CelestialGauge.modelRange(model.outlook(night),basis:night.basis), closure=model.closure(night.park), danger=model.danger(night.park)
        let card=ShareCard(night:night,why:why,range:range,closure:closure,danger:danger)
        let artwork=ShareArtwork(night:night,shape:.card,why:why,range:range,palette:nil,scale:displayScale,closure:closure,danger:danger)
        let preview=ShareArtwork(night:night,shape:.card,why:why,range:range,palette:palette,scale:displayScale,closure:closure,danger:danger)
        ShareLink(item:artwork,message:Text(card.message),preview:SharePreview(String(localized:"\(night.score.value) out of 100 at \(night.park.shortName)"),image:preview)) { Label("Share this night",systemImage:"square.and.arrow.up") }
            .secondaryAction().accessibilityValue(card.summary).accessibilityHint(ShareCard.hint(palette))
    }
}
extension ShareCard {
    /// In night vision the share buttons say what leaves the app: the image is not red.
    static func hint(_ palette:NyxPalette)->String { palette.nightVision ? String(localized:"Shares a full-color image.") : "" }
}
#Preview("Share card") { let m=PlanModel();if let p=m.home { ShareCard(night:m.night(p),why:"Moon-free through all of true darkness").environment(\.nyxReduceMotion,true) } }
#Preview("Share card • crescent and models' range") {
    let m=PlanModel()
    if let p=m.home { ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:6)),why:"Moon-free for 70% of true darkness",range:72...86).environment(\.nyxReduceMotion,true) }
}
#Preview("Share card • preview in night vision") {
    let m=PlanModel()
    if let p=m.home { ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:6))).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).environment(\.nyxReduceMotion,true).modifier(NightVisionFilter(enabled:true)) }
}
/// The longest card: a two-line park name, the models' range, a why line and the Moon drawn.
/// Try it in Spanish as well (the scheme's App Language); the Moon shrinks before the words move.
#Preview("Share card • longest words") {
    let m=PlanModel()
    if let p=m.parks.first(where:{ $0.id=="blca" }) {
        ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:6)),why:"Moon-free for 70% of true darkness",range:58...86).environment(\.nyxReduceMotion,true)
    }
}
#Preview("Share card • closure") {
    let m=PlanModel()
    if let p=m.home { ShareCard(night:m.night(p),why:"Moon-free through all of true darkness",closure:"Keys View Road closed at night").environment(\.nyxReduceMotion,true) }
}
/// A long closure headline with the models' range and a why line: held to three lines, the Moon shrinks first.
#Preview("Share card • long closure") {
    let m=PlanModel()
    if let p=m.parks.first(where:{ $0.id=="blca" }) {
        ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:6)),why:"Moon-free for 70% of true darkness",range:58...86,
                  closure:"East Portal Road closed to all vehicles for rockfall repair through the end of the month").environment(\.nyxReduceMotion,true)
    }
}
#Preview("Share card • danger") {
    let m=PlanModel()
    if let p=m.home { ShareCard(night:m.night(p),why:"Moon-free through all of true darkness",danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.").environment(\.nyxReduceMotion,true) }
}
/// A long danger headline, held to three lines as a closure is.
#Preview("Share card • long danger") {
    let m=PlanModel()
    if let p=m.parks.first(where:{ $0.id=="blca" }) {
        ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:6)),why:"Moon-free for 70% of true darkness",range:58...86,
                  danger:"Rockfall hazard along the inner canyon routes after heavy rain; stay back from the rim after dark and check with a ranger").environment(\.nyxReduceMotion,true)
    }
}
#Preview("Share story • danger") { let m=PlanModel();if let p=m.home { ShareCard(night:m.night(p),shape:.story,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.").environment(\.nyxReduceMotion,true) } }
#Preview("Share story • closure") { let m=PlanModel();if let p=m.home { ShareCard(night:m.night(p),shape:.story,closure:"Keys View Road closed at night").environment(\.nyxReduceMotion,true) } }
#Preview("Share story") { let m=PlanModel();if let p=m.home { ShareCard(night:m.night(p),shape:.story,why:"Milky Way core 8:10 PM – 11:30 PM").environment(\.nyxReduceMotion,true) } }
#Preview("Share story • gibbous") { let m=PlanModel();if let p=m.home { ShareCard(night:m.night(p,on:p.date(m.tonight(p),addingDays:12)),shape:.story).environment(\.nyxReduceMotion,true) } }
#if DEBUG
/// `-nyx-screen share`: the card as people receive it, the exported image (fixed-size artwork, never
/// live text) with its spoken summary. The export is always drawn in starlight; in night vision the
/// app's own filter reddens it on this screen, as the share sheet's preview is drawn red.
/// `-nyx-share-night N` shows the night N days ahead (a crescent, a gibbous Moon). The forecast
/// fixtures apply (`-nyx-state agree|disagree`), so the models' range can be seen on the card.
struct ShareCardReview:View {
    @Environment(\.displayScale) private var displayScale
    @Environment(PlanModel.self) private var model
    let park:Park
    let daysAhead:Int
    @State private var image:UIImage?
    var body:some View {
        let night=model.night(park,on:park.date(model.tonight(park),addingDays:daysAhead))
        let range=CelestialGauge.modelRange(model.outlook(night),basis:night.basis), up=model.whatsUp(night), why=ShareCard.why(night:night,core:up.core,coreNight:up.coreNight)
        let closure=model.closure(park), danger=model.danger(park)
        let artwork=ShareArtwork(night:night,shape:.card,why:why,range:range,palette:nil,scale:displayScale,closure:closure,danger:danger)
        Group {
            if let image {
                Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:ShareCard.Format.card.size.width)
                    .clipShape(RoundedRectangle(cornerRadius:24)).padding(16)
                    .accessibilityLabel(ShareCard(night:night,why:why,range:range,closure:closure,danger:danger).summary).accessibilityIgnoresInvertColors()
            } else { Color.black }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.black)
        .task { await model.refreshForecasts(watching:[park]) }
        // Redrawn when the forecast (or its fixture) changes the night's score, basis or range.
        .task(id:artwork.key) { image=artwork.image() }
    }
}
#endif
