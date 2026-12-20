import SwiftUI

enum GuideMode {
    case planning,learn(Essay)
    var title:String { switch self { case .planning:String(localized:"Ask Nyx");case .learn:String(localized:"Another way to see it") } }
}
/// Ask Nyx: questions about parks and nights, answered on this iPhone by the system model from
/// records Nyx computed (and records it looks up through its tools). The records are shown as Nyx's
/// own rows; each citation is a chip that finds its record. Only offered while the model is available.
struct GuideView:View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let mode:GuideMode
    @State private var guide=OnDeviceGuide()
    @State private var question=""
    /// The question as it was asked, shown above its answer.
    @State private var asked=""
    @State private var requestID=0
    /// The last request answered in full, so coming back from a record's page never asks again.
    @State private var answeredID=0
    /// The records as the model saw them for the question on screen, so the citations keep
    /// pointing at the rows they cite while forecasts and the starting point move on.
    @State private var sent:[GuideFact]?
    /// The record a citation chip pointed to, briefly lit.
    @State private var lit:Int?
    /// The uncited records under a checked answer, folded until opened.
    @State private var othersOpen=false
    @FocusState private var typing:Bool
    /// The tools find the curated parks, saved spots and the world catalogue by name.
    private var lookup:NightLookup { Self.lookup(model) }
    /// Forecast ages on the app's clock (`present`), so model spread, "not yet" and ties agree with the park
    /// page; tonight itself on `today`, so it is the Tonight tab's night even just after sunrise.
    static func lookup(_ model:PlanModel)->NightLookup {
        NightLookup(parks:model.parks,forecasts:model.forecasts,now:model.present,details:model.details,others:model.spots+model.catalog,closed:model.closedParks,endangered:model.endangeredParks,today:model.today,aurora:model.aurora)
    }
    /// The places in reach, weighed as Tonight weighs them (`TonightReach`): from a US starting point with
    /// only US places in range, the national parks; otherwise every place in range (`PlanModel.wholeReach`).
    /// Nil while Tonight shows its loader: before the world catalogue is read abroad or near a border, and
    /// abroad until tonight at all of them is worked out (begun as the page opens, and done already when
    /// Tonight has been seen): the records wait, so they never name a place other than Tonight's.
    /// `-nyx-state loading` (DEBUG captures) holds it, as on Tonight and in Assistive Access.
    private var inReach:[Park]? { DebugScenario.state=="loading" ? nil : model.wholeReach }
    /// Planning, with a starting point, while the places in reach are still being worked out (`inReach`).
    private var waitsForReach:Bool { mode.isPlanning && model.home != nil && inReach == nil }
    /// Where a record's access stands, in Nyx's own fixed words (`PlanModel.guideAccess`); a closure
    /// is already flagged in the night's own line (`NightLookup.describe`).
    private func closures(_ park:Park,lookup:NightLookup)->String? { lookup.closed.contains(park.id) || lookup.endangered.contains(park.id) ? nil : model.guideAccess(park) }
    /// The records the model is given, each with what its row shows kept as data (`GuideFact`).
    private var records:[GuideFact] {
        switch mode {
        case .planning:
            guard let home=model.home, let inReach else { return [] }
            let best=Array(model.ranked(inReach).prefix(3))
            let lookup=lookup
            let start=model.location.latitude != nil ? String(localized:"Starting point: the device location. Distances are straight-line estimates.")
                : model.homePlace.map { String(localized:"Starting point: \($0.label). Distances are straight-line estimates.") }
                ?? String(localized:"Starting park: \(home.shortName). Distances are straight-line estimates.")
            return best.flatMap { park in model.nights(park,from:model.tonight(park),count:3).map { night in
                var fact=lookup.fact(night)
                fact.text=Phrase.sentences([fact.text]+[closures(park,lookup:lookup)].compactMap { $0 })
                return fact
            } }+[GuideFact(text:start)]
        case .learn(let essay): return [GuideFact(text:String(essay.content.prefix(6500)))]
        }
    }
    /// Whether `records` has anything in it, without ranking parks again to find out: it is empty
    /// only when planning has no starting park, or waits for the places in reach (the starting-point
    /// record is always there otherwise).
    private var hasRecords:Bool { !mode.isPlanning || (model.home != nil && !waitsForReach) }
    /// Questions the tools can answer, for an empty page.
    private var suggestions:[String] {
        switch mode {
        case .planning:
            // From a starting point abroad, the examples name its own place and town rather than Utah's.
            if let home=model.home, let from=model.origin, !USOutline.contains(latitude:from.latitude,longitude:from.longitude) {
                [String(localized:"Best night at \(home.shortName) this month"),
                 String(localized:"Darkest place within \(SearchRadius.label(model.radiusMeters)) of \(model.originName) this weekend"),
                 String(localized:"When does the core rise at \(home.shortName) tonight?")]
            } else {
                // The distance in the reader's own units and radius ("300 mi", "500 km"), as Tonight writes it.
                [String(localized:"Best night at Arches this month"),String(localized:"Darkest park within \(SearchRadius.label(model.radiusMeters)) of Denver this weekend"),String(localized:"When does the core rise at Big Bend tonight?")]
            }
        case .learn: [String(localized:"Explain the main idea in plain language")]
        }
    }
    private var defaultPrompt:String {
        switch mode { case .planning:String(localized:"Which of these parks and nights looks most promising, and what is still uncertain?");case .learn:String(localized:"Explain the main idea in plain language for someone new to stargazing.") }
    }
    var body:some View {
        let shown=sent ?? records
        ScrollViewReader { proxy in
            ScrollView { VStack(alignment:.leading,spacing:22) {
                Text("Written on this iPhone from the records below. Check them before making plans.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
                if !asked.isEmpty { Text(asked).font(.headline).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader) }
                if !guide.lookups.isEmpty { GuideLookups(lines:guide.lookups) }
                // The streaming words live in their own view, so each new part redraws only the
                // answer, never the records below it.
                GuideAnswerBlock(guide:guide,shown:shown,lit:$lit)
                if let error=guide.error { Text(error).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true) }
                // Not while the records wait: until the world catalogue is read, abroad, the examples would name
                // the nearest national park (an ocean away) rather than the starting point's own place.
                if asked.isEmpty && !guide.loading && !waitsForReach { suggestionChips }
                if case .learn = mode {
                    // The source is the essay the reader just left; don't print it twice.
                    Text("Source: the essay you were reading.").font(.caption).foregroundStyle(palette.muted)
                } else if sent == nil && waitsForReach {
                    // Abroad, the records wait until every place in reach is weighed, as Tonight's answer does.
                    // One caption, the loader's own, in Assistive Access's words.
                    ConstellationLoader(caption:"Finding tonight's darkest place").frame(maxWidth:.infinity)
                } else {
                    GuideRecords(all:(shown+guide.lookedUp.map(\.fact)).map { GuideRecord($0) },citations:checkedCitations,lit:lit,othersOpen:$othersOpen)
                }
            }.padding(NyxMetrics.pagePadding).readableColumn() }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(DebugScenario.number("-nyx-scroll").map { UnitPoint(x:0.5,y:$0) } ?? (DebugScenario.isEnabled("bottom") ? .bottom : .top))
            .onChange(of:lit) { _,index in
                guard let index else { return }
                // A folded record opens first, then scrolls into view once it is laid out.
                let count=shown.count+guide.lookedUp.count
                if let order=checkedCitations.flatMap({ GuideRecords.order(count:count,citations:$0) }), order.folded.contains(index), !othersOpen {
                    othersOpen=true
                    Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(80))
                        withAnimation(systemReduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo("record-\(index)",anchor:.center) }
                    }
                    return
                }
                withAnimation(systemReduceMotion ? nil : NyxMotion.spring) { proxy.scrollTo("record-\(index)",anchor:.center) }
            }
        }
        .safeAreaBar(edge:.bottom) { inputBar }
        .background(NightBackground()).navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
        .task(id:requestID) {
            guard requestID>0, requestID != answeredID else {
                // Opening Ask Nyx makes and warms the session the first question will use.
                if requestID == 0 { guide.prepare(lookup:tools) }
                return
            }
            await guide.answer(question:asked.isEmpty ? defaultPrompt : asked,context:(sent ?? records).map(\.text),lookup:tools)
            guard !Task.isCancelled else { return }
            answeredID=requestID
            // Said once, at the end: nothing is announced while the answer streams.
            AccessibilityNotification.Announcement(guide.error ?? String(localized:"Numbers checked")).post()
        }
        // Planning abroad: tonight at every place in reach, so the records name Tonight's place (`inReach`).
        .task(id:mode.isPlanning ? TonightReach.key(model.placesInReach().places,night:model.today) : nil) {
            if mode.isPlanning { await model.prepareReach(model.placesInReach().places) }
        }
        #if DEBUG
        // The fixture copies the records, so it waits for the places in reach as a real question does.
        .task(id:hasRecords) {
            guard hasRecords, sent == nil, let state=DebugScenario.state, state == "streaming" || state == "answered" else { return }
            showFixture(checked:state == "answered")
        }
        #endif
    }
    #if DEBUG
    /// `-nyx-state streaming|answered`: a question with real lookups from the engine (best nights
    /// and what's up at Arches) and sample words built from those records' own figures, as they
    /// look mid-stream (muted) or checked. DEBUG only; the model is never imitated in a build.
    private func showFixture(checked:Bool) {
        // The park's own tonight, as a question about tonight reaches the tools: never the device's
        // calendar day, which can be a day past the park's night and would date the lookups wrongly.
        let today="tonight"
        let best=lookup.bestNightFacts(park:"Arches",from:today,nights:30,limit:3)
        let tonight=lookup.whatsUpFacts(park:"Arches",on:today).prefix(1)
        let found=best+tonight
        let records=records
        guard let first=found.first.map({ GuideRecord($0) }), let park=first.park, let night=first.night, let score=first.score else { return }
        let words="The best of the next 30 nights at Arches is \(park.dayLabel(night)), at \(score) out of 100, \(first.band ?? ""). Check the clouds and park alerts again closer to the night."
        let shown=checked ? words : String(words.prefix(words.count*3/5))
        asked=suggestions[0]; sent=records
        guide.showFixture(text:shown,citations:[records.count],lookups:[lookup.bestNightsLookup(park:"Arches",from:today,nights:30),lookup.whatsUpLookup(park:"Arches",on:today)],
                          lookedUp:found.enumerated().map { (records.count+$0.offset,$0.element) },checked:checked)
    }
    #endif
    /// A checked planning answer's citations; nil while it streams, before a question and in Learn,
    /// where the records stay one list.
    private var checkedCitations:[Int]? {
        mode.isPlanning && guide.checked && !guide.loading ? guide.citations : nil
    }
    /// Planning gets tools that call the engine; explainers reason over their records only.
    private var tools:NightLookup? { mode.isPlanning ? lookup : nil }
    private func ask(_ text:String) {
        let trimmed=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, !guide.loading, hasRecords else { return }
        asked=trimmed; question=""; typing=false; lit=nil; othersOpen=false; sent=records; requestID+=1
    }
    /// A glass bar floating over the night, pinned to the bottom; solid where glass would cost contrast.
    private var inputBar:some View {
        let shape=RoundedRectangle(cornerRadius:NyxMetrics.heroRadius,style:.continuous)
        return HStack(alignment:.bottom,spacing:10) {
            // A placeholder never wraps: at accessibility sizes the long one was cut off mid-word.
            TextField(typeSize.isAccessibilitySize ? "Ask Nyx" : mode.isPlanning ? "Ask about parks and nights" : "Ask about this essay",text:$question,axis:.vertical)
                .lineLimit(1...4).focused($typing).submitLabel(.send)
                .onSubmit { ask(question) }
                // A 44 pt row on both releases (iOS 26's padded field stood 7 pt taller), with a small inset once it wraps.
                .padding(.vertical,4).frame(minHeight:44)
            Button { ask(question) } label:{ Image(systemName:"arrow.up.circle.fill").font(.title).foregroundStyle(palette.ink) }
                .buttonStyle(.plain).frame(minWidth:44,minHeight:44).padding(.vertical,typeSize.isAccessibilitySize ? 4 : 0)
                .disabled(question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || guide.loading || !hasRecords)
                .accessibilityLabel("Ask").accessibilityInputLabels([Text("Ask"),Text("Send")])
        }
        .padding(.leading,18).padding(.trailing,8)
        .nyxGlass(shape,role:.pill)
        .padding(.horizontal,16).padding(.bottom,8)
        .frame(maxWidth:WideLayout.readableWidth).frame(maxWidth:.infinity)
    }
    private var suggestionChips:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Try asking").font(.caption.weight(.medium)).foregroundStyle(palette.muted)
            FlowLayout(spacing:8) {
                ForEach(suggestions,id:\.self) { text in
                    Button { ask(text) } label:{ chip(Text(text)) }.buttonStyle(.plain).disabled(!hasRecords)
                }
            }
        }
    }
    private func chip(_ text:Text)->some View { GuideChip(text:text) }
}
private extension GuideMode { var isPlanning:Bool { if case .planning = self { true } else { false } } }

/// The records under an answer, each under its own number and id, so chips and the model's
/// citations find them wherever they sit. Once a planning answer is checked (`cited` is set), the
/// records it cites come first and the rest fold under "N other records", a disclosure;
/// otherwise one list in the order the model saw them.
struct GuideRecords: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    let all:[GuideRecord]
    /// A checked answer's citations (record indices); nil keeps one list.
    var citations:[Int]?=nil
    var lit:Int?=nil
    @Binding var othersOpen:Bool
    var body: some View {
        let nights=all.map(night)
        // One basis for every scored night is said once, above the records, not in each row.
        let bases=Set(nights.compactMap { $0.map(GuideRecordRow.basis) })
        let shared=bases.count == 1 && nights.compactMap({ $0 }).count>1 ? bases.first : nil
        let rows=Array(all.enumerated()), order=citations.flatMap { GuideRecords.order(count:all.count,citations:$0) }
        // A park's closure and way there on its first row as read (cited rows first), not on each of its nights.
        let firsts=GuideRecords.firstPerPark(all,shown:order.map { $0.cited+$0.folded } ?? Array(all.indices))
        VStack(alignment:.leading,spacing:0) {
            Eyebrow(text:"The records").padding(.bottom,shared == nil ? 8 : 4)
            if let shared {
                Text(GuideRecordRow.sharedCaption(shared,nights:nights.compactMap { $0 })).font(.caption).foregroundStyle(palette.muted)
                    .fixedSize(horizontal:false,vertical:true).padding(.bottom,8)
            }
            if let order {
                let first=order.cited.map { rows[$0] }, others=order.folded.map { rows[$0] }
                recordRows(first,nights:nights,shared:shared,firsts:firsts)
                if !others.isEmpty {
                    Divider().overlay(palette.rule)
                    DisclosureGroup(isExpanded:$othersOpen) {
                        VStack(alignment:.leading,spacing:0) { Divider().overlay(palette.rule); recordRows(others,nights:nights,shared:shared,firsts:firsts) }
                    } label:{
                        Text("\(others.count) other records").font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
                    }
                    .disclosureGroupStyle(RecordsDisclosureStyle()).padding(.horizontal,8)
                }
            } else {
                recordRows(rows,nights:nights,shared:shared,firsts:firsts)
            }
        }
    }
    /// Which records lead and which fold, in the order the model saw them: the cited ones that exist
    /// first, the rest after. Nil when no citation names a record, so the records stay one list;
    /// `folded` is empty when every record is cited, and no disclosure is drawn.
    nonisolated static func order(count:Int,citations:[Int])->(cited:[Int],folded:[Int])? {
        let cited=Set(citations.filter { $0>=0 && $0<count })
        guard !cited.isEmpty else { return nil }
        let indices=Array(0..<max(0,count))
        return (indices.filter { cited.contains($0) },indices.filter { !cited.contains($0) })
    }
    /// The record that says each park's closure and access note: the first of that park's records in
    /// the order they are shown (`shown`, record indices). Records with no park say nothing of the kind.
    static func firstPerPark(_ records:[GuideRecord],shown:[Int])->Set<Int> {
        var seen=Set<String>()
        return Set(shown.filter { index in records.indices.contains(index) && records[index].park.map { seen.insert($0.id).inserted } == true })
    }
    private func recordRows(_ rows:[(offset:Int,element:GuideRecord)],nights:[Night?],shared:String?,firsts:Set<Int>)->some View {
        ForEach(Array(rows.enumerated()),id:\.element.offset) { position,item in
            let index=item.offset, record=item.element, says=firsts.contains(index)
            GuideRecordRow(number:index+1,record:record,night:nights[index],showsBasis:shared == nil,closure:says ? record.park.flatMap { model.closure($0) } : nil,danger:says ? record.park.flatMap { model.danger($0) } : nil,showsAccess:says,lit:lit==index)
                .id("record-\(index)")
            if position<rows.count-1 { Divider().overlay(palette.rule) }
        }
    }
    /// The night a scored park record is about, as Nyx scores it, for the row's Moon and basis.
    private func night(_ record:GuideRecord)->Night? {
        guard record.score != nil, let park=record.park, let night=record.night else { return nil }
        return model.night(park,on:night)
    }
}
/// The folded records' disclosure: the words and a chevron in starlight (the system's chevron is
/// pure white outside a List, and pure white on black is off the palette). One button
/// that says whether it is expanded or collapsed, as the system's own disclosure does; the rows appear
/// without a custom animation.
private struct RecordsDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration:Configuration)->some View { RecordsDisclosure(configuration:configuration) }
}
private struct RecordsDisclosure: View {
    @Environment(\.nyx) private var palette
    @Environment(\.layoutDirection) private var layoutDirection
    let configuration:DisclosureGroupStyleConfiguration
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            Button { configuration.isExpanded.toggle() } label:{
                HStack(spacing:8) {
                    configuration.label
                    // Forward in the reading direction, turned down when open (the other way round in a right-to-left language).
                    Image(systemName:"chevron.forward").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                        .rotationEffect(.degrees(configuration.isExpanded ? (layoutDirection == .rightToLeft ? -90 : 90) : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? Text("Expanded") : Text("Collapsed"))
            if configuration.isExpanded { configuration.content }
        }
    }
}
/// A vertical line down the middle of its frame, inset at both ends: the streaming answer's
/// dashed margin rule.
nonisolated private struct StreamingRule: Shape {
    func path(in rect:CGRect)->Path {
        var path=Path()
        path.move(to:CGPoint(x:rect.midX,y:rect.minY+4))
        path.addLine(to:CGPoint(x:rect.midX,y:max(rect.minY+4,rect.maxY-4)))
        return path
    }
}
/// The answer as it arrives: the constellation loader until the first checked words, the words
/// muted beside a dashed margin rule while they stream, then starlight with "Numbers checked against the records" and one chip per
/// cited record. It reads the guide's streaming text itself, so only this view redraws with each
/// new part, never the records.
private struct GuideAnswerBlock: View {
    @Environment(\.nyx) private var palette
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let guide:OnDeviceGuide
    let shown:[GuideFact]
    @Binding var lit:Int?
    var body: some View {
        if guide.loading && guide.text.isEmpty { ConstellationLoader().frame(maxWidth:.infinity) }
        if !guide.text.isEmpty {
            // Muted while it streams, each part already checked against the records; starlight
            // once the whole answer has passed. VoiceOver reads it only then, and no live region
            // speaks the words as they come. A dashed rule in the margin marks the words as still
            // arriving by shape as well, for night vision (where muted and starlight are the same
            // red) and Differentiate Without Color: dashes are Nyx's mark for "not yet final". It
            // sits outside the text, so nothing reflows when it goes.
            Text(guide.text).font(.system(.body,design:.serif)).lineSpacing(6).foregroundStyle(guide.checked ? palette.ink : palette.muted)
                .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                .overlay(alignment:.leading) {
                    if !guide.checked {
                        StreamingRule().stroke(palette.line,style:StrokeStyle(lineWidth:1.5*palette.stroke,lineCap:.round,dash:[2,5]))
                            .frame(width:2).offset(x:-12).transition(.opacity).accessibilityHidden(true)
                    }
                }
                .accessibilityHidden(!guide.checked)
                .animation(systemReduceMotion ? nil : NyxMotion.spring,value:guide.checked)
            if guide.checked || guide.loading { status }
            if guide.checked { citationChips }
        }
    }
    /// Where the answer stands, for every reader: still being checked while it streams (the one
    /// thing VoiceOver finds then, never announced), checked once it has passed. In night vision,
    /// where muted and starlight are the same red, this line is how the answer shows its work.
    private var status:some View {
        HStack(alignment:.center,spacing:6) {
            if guide.checked { Image(systemName:"checkmark.seal").foregroundStyle(palette.ink) }
            else { ProgressView().controlSize(.mini).tint(palette.muted) }
            // "Numbers": the check confirms each cited record exists and every figure appears in the
            // records, not which night a figure belongs to, so the line claims no more than that.
            Text(guide.checked ? "Numbers checked against the records" : "Checking the numbers against the records")
                .fixedSize(horizontal:false,vertical:true)
        }
        .font(.caption).foregroundStyle(palette.muted)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(guide.checked ? Text("Numbers checked against the records") : Text("Checking the numbers against the records"))
        // Text to read, not a control: one caption line tall, it would otherwise be taken for a too-small target.
        .accessibilityAddTraits(.isStaticText)
    }
    /// One chip per cited record: "1 · Arches, Fri, Oct 9". A tap finds the record below.
    private var citationChips:some View {
        let all=shown+guide.lookedUp.map(\.fact)
        return VStack(alignment:.leading,spacing:8) {
            Text("Sources").font(.caption.weight(.medium)).foregroundStyle(palette.muted)
            FlowLayout(spacing:8) {
                ForEach(guide.citations,id:\.self) { id in
                    let record=all.indices.contains(id) ? GuideRecord(all[id]) : nil
                    Button { lit=id; Task { try? await Task.sleep(for:.seconds(2)); if lit==id { lit=nil } } } label:{ GuideChip(text:Text(record?.chip(number:id+1) ?? String(localized:"Record \(id+1)"))) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows this record below.")
                }
            }
        }
    }
}
/// A suggestion or citation chip: starlight words in a hairline lozenge, at least 44 pt tall (an action,
/// so not amber, which stays with the score and light). A capsule on one line; its corners stay 22 pt when
/// the words wrap, so a two- or three-line chip keeps straight sides instead of rounding into its text.
private struct GuideChip: View {
    @Environment(\.nyx) private var palette
    let text:Text
    private let shape=RoundedRectangle(cornerRadius:NyxMetrics.controlRadius,style:.continuous)
    var body: some View {
        text.font(.subheadline).foregroundStyle(palette.ink).multilineTextAlignment(.leading)
            .padding(.vertical,8).padding(.horizontal,14).frame(minHeight:44)
            .background(shape.fill(palette.ink.opacity(palette.nightVision ? 0 : 0.06))).overlay(shape.stroke(palette.line,lineWidth:0.5*palette.stroke))
            .contentShape(shape)
    }
}
/// A record as Nyx's own row shows it: the park, the night, the score, and one line for the rest.
struct GuideRecord: Equatable {
    let park:Park?
    let night:Date?
    let score:Int?
    let band:String?
    let line:String
    /// A "parks near" record's distance ("220 miles straight-line from Denver, CO"). Nil for every
    /// other record.
    let detail:String?
    /// From the record's data, kept beside its words (`GuideFact`), so the row is the same in every
    /// language: the words are the line only for a record with no place (a starting point, no match).
    init(_ fact:GuideFact) {
        park=fact.place; night=fact.night; score=fact.score
        band=fact.band.flatMap { $0.isEmpty ? nil : $0 }
        detail=fact.detail
        line=fact.line ?? (fact.place == nil ? fact.text : "")
    }
    /// Read back from English words alone ("Arches; Fri, Oct 9 (2026-10-09); score 94/100 Pristine; …"),
    /// for a record that carries no data of its own.
    init(_ text:String,parks:[Park],tonight:(Park)->Date) {
        let parts=text.components(separatedBy:"; ").map { $0.trimmingCharacters(in:.whitespaces) }
        // The longest name the record starts with, so "Sequoia" never claims "Sequoia and Kings Canyon".
        let park=parks.filter { text.hasPrefix($0.shortName) }.max { $0.shortName.count<$1.shortName.count }
        self.park=park
        let iso=text.firstMatch(of:/\d{4}-\d{2}-\d{2}/).map { String($0.output) }
        if let park, let day=iso.flatMap(TripDay.init(iso:)) { night=day.evening(in:park) }
        else if let park, text.contains("tonight") || text.contains("Tonight") { night=tonight(park) }
        else { night=nil }
        let scored=text.firstMatch(of:/(\d{1,3})\/100 ?([^;.]*)/)
        score=scored.flatMap { Int($0.output.1) }
        band=scored.map { String($0.output.2).trimmingCharacters(in:.whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        let rest=parts.enumerated().filter { index,part in
            // The park's own name (or "Arches, UT") is the row's title, not part of its line.
            if index==0 && park != nil && !part.contains(":") { return false }
            if part.contains("/100") { return false }
            if index==1 && (iso.map { part.contains($0) } ?? false) { return false }
            return true
        }.map(\.element)
        line=rest.joined(separator:" · ")
        detail=park != nil && parts.count>1 && parts[0].contains(",") && !parts[1].contains("/100") ? parts[1] : nil
    }
    /// The chip's words: the record's number, park and night.
    func chip(number:Int)->String {
        guard let park else { return String(localized:"Record \(number)") }
        guard let night else { return "\(number) · \(park.shortName)" }
        return "\(number) · \(park.shortName), \(park.dayLabel(night))"
    }
}
/// One record as a compact row: its number (the citations name it), park and night, a score chip,
/// and one line. A park's scored night speaks Nyx: what its clouds rest on (unless every record
/// shares it, said once above the records), the Moon's phase and how much of it is lit, and the
/// park's closure. The model's own wording of the record stays the model's input, never the row.
/// Other records (a starting point, a sky event) keep their line. A record about a park's night
/// opens that night.
struct GuideRecordRow: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(PlanModel.self) private var model
    /// A save from the record's menu could not be stored.
    @State private var saveFailed=false
    let number:Int
    let record:GuideRecord
    var night:Night?=nil
    var showsBasis=true
    var closure:String?=nil
    /// Where none stands, the park's danger alert (`PlanModel.danger`), in the closure's place.
    var danger:String?=nil
    /// The park's access note: on the park's first record only (`GuideRecords.firstPerPark`).
    var showsAccess=true
    var lit=false
    /// What a night's clouds rest on, in the app's short words.
    static func basis(_ night:Night)->String {
        switch night.basis {
        case .forecast: String(localized:"\(Int((night.cloudCover ?? 0).rounded()))% cloud forecast")
        case .blended: String(localized:"\(Int((night.cloudCover ?? 0).rounded()))% cloud forecast, an early look")
        case .usual: night.basisLabel ?? String(localized:"No cloud forecast yet")
        }
    }
    /// The Moon beside its percentage. Below 5% lit the phase symbol's crescent would read as a
    /// third of the disc beside "2% lit", so the row draws the new Moon's outline there.
    /// Turned for the southern sky, as `MoonSymbol` is.
    static func moonGlyph(_ night:Night)->some View {
        let moon=night.sky.moon
        return Image(systemName:moon.negligible ? "moonphase.new.moon" : moon.symbolName(southern:night.park.latitude<0))
    }
    /// The basis said once above the records: on the usual clouds, the longer line every surface
    /// uses (`Night.basisLine`), which also says what the score counts instead, when all the nights share it.
    static func sharedCaption(_ basis:String,nights:[Night])->String {
        let lines=Set(nights.filter { $0.basis == .usual }.compactMap(\.basisLine))
        guard nights.contains(where:{ $0.basis == .usual && $0.basisLabel == basis }), lines.count == 1, let line=lines.first else { return basis }
        return line
    }
    var body: some View {
        Group {
            if let park=record.park {
                NavigationLink { ParkDetailView(park:park,initialDate:record.night) } label:{ content }.buttonStyle(.plain)
                    .accessibilityHint("Opens that night at the park.")
                    // A park in Ask Nyx's records is a park row like any other: its menu, highlight and drag.
                    // Not "Show in Plan": Ask Nyx stands on Plan's own stack, so Plan would not come forward.
                    .parkRowActions(park,showsPlan:false) { saveFailed=true }
                    .parkSaveAlert(isPresented:$saveFailed,journalUnavailable:model.journalUnavailable)
            } else { content }
        }
        .accessibilityElement(children:.combine)
    }
    /// A cited row's fill through night vision: muted words on it fall under 4.5:1 for protan eyes, so they
    /// are in ink there (`quiet`), on no more fill than in starlight (at 20%, ink itself falls short).
    private var onFill:Bool { lit && palette.nightVision }
    private var quiet:Color { onFill ? palette.ink : palette.muted }
    /// Side by side at most sizes; at accessibility sizes the number, the lines and the score
    /// stack, so a park's name and its band are never broken mid-word.
    private var content:some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment:.leading,spacing:6) {
                    badge
                    lines
                    if let score=record.score {
                        HStack(alignment:.firstTextBaseline,spacing:8) { scoreNumeral(score); bandLabel }
                            .accessibilityElement(children:.combine).accessibilityLabel(String(localized:"\(score) out of 100, \(record.band ?? "")"))
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            } else {
                HStack(alignment:.top,spacing:12) {
                    badge
                    lines
                    Spacer(minLength:8)
                    if let score=record.score {
                        VStack(alignment:.trailing,spacing:0) { scoreNumeral(score); bandLabel.multilineTextAlignment(.trailing) }
                            .accessibilityElement(children:.combine).accessibilityLabel(String(localized:"\(score) out of 100, \(record.band ?? "")"))
                    }
                }
            }
        }
        .padding(.vertical,12).padding(.horizontal,8)
        .background { if lit { RoundedRectangle(cornerRadius:NyxMetrics.chipRadius).fill(palette.ink.opacity(0.1)) } }
        .contentShape(Rectangle())
    }
    private var badge:some View {
        Text("\(number)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(quiet)
            .frame(minWidth:24,minHeight:24).padding(.horizontal,typeSize.isAccessibilitySize ? 8 : 0)
            .overlay(Capsule().stroke(palette.line,lineWidth:0.8)).fixedSize()
            .accessibilityLabel(String(localized:"Record \(number)"))
    }
    private var lines:some View {
        VStack(alignment:.leading,spacing:4) {
            if let park=record.park {
                Text(park.shortName).font(.system(.headline,design:.serif)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
                if let night=record.night { Text(park.dayLabel(night)).font(.caption).foregroundStyle(quiet) }
            }
            if let night { nightLines(night) }
            else if !record.line.isEmpty { Text(record.line).font(.subheadline).foregroundStyle(record.park == nil ? palette.ink : quiet).lineLimit(typeSize.isAccessibilitySize ? nil : 3).fixedSize(horizontal:false,vertical:true) }
        }
    }
    private func scoreNumeral(_ score:Int)->some View {
        Text("\(score)").scoreNumeral(.title2,accent:palette.accent)
    }
    @ViewBuilder private var bandLabel:some View {
        if let band=record.band { Text(band).font(.caption2).foregroundStyle(quiet) }
    }
    /// A scored night: a "parks near" record's distance (its second part, the only thing the row
    /// cannot work out itself), the Moon and the basis, the closure, and how to get there.
    @ViewBuilder private func nightLines(_ night:Night)->some View {
        if let distance=record.detail { Text(distance).font(.subheadline).foregroundStyle(quiet).fixedSize(horizontal:false,vertical:true) }
        let moon=night.sky.moon
        let line=showsBasis ? "\(moon.litText) · \(Self.basis(night))" : moon.litText
        Label { Text(line).fixedSize(horizontal:false,vertical:true) } icon:{ Self.moonGlyph(night).accessibilityHidden(true) }
            .font(.subheadline).foregroundStyle(quiet).labelStyle(GuideLineLabelStyle())
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(showsBasis ? Phrase.sentences([moon.spoken,Self.basis(night)]) : moon.spoken)
        // Said as every closure is, on screen and to VoiceOver ("Closure alert: …").
        if let closure { ClosureLabel(closure,centered:false,font:.subheadline.weight(.medium)) } else if let danger { DangerLabel(danger,font:.subheadline.weight(.medium)) }
        if showsAccess, let park=record.park { AccessNoteLabel(park:park).environment(\.nyx,onFill ? NyxPalette(nightVision:true,highContrast:true,brighterRed:palette.brighterRed) : palette) }
    }
}
/// An icon and its line on one baseline, the icon in a fixed column so lines align.
private struct GuideLineLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo:.subheadline) private var column=18
    func makeBody(configuration:Configuration)->some View {
        HStack(alignment:.firstTextBaseline,spacing:6) { configuration.icon.frame(width:column); configuration.title }
    }
}
/// What Ask Nyx looked up for this answer, one line per lookup as it happens, in the tool's own
/// terms: "Best nights · Arches · 30 nights from Oct 9". One VoiceOver element whose value grows,
/// never a new stop for each lookup.
struct GuideLookups: View {
    @Environment(\.nyx) private var palette
    let lines:[String]
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("Looked up").font(.caption.weight(.medium)).foregroundStyle(palette.muted)
            ForEach(Array(lines.enumerated()),id:\.offset) { _,line in
                Label { Text(line).fixedSize(horizontal:false,vertical:true) } icon:{ Image(systemName:"magnifyingglass") }
                    .font(.footnote).foregroundStyle(palette.muted).labelStyle(GuideLineLabelStyle())
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text("Looked up"))
        .accessibilityValue(Self.spoken(lines))
    }
    /// The lines as sentences, punctuated as the language does it: a line ending in a date's own
    /// period ("31. Okt.") takes no second one, and Japanese joins with "。".
    static func spoken(_ lines:[String])->String { Phrase.sentences(lines) }
}
/// Chips that wrap onto as many lines as they need, left to right.
struct FlowLayout: Layout {
    var spacing:Double=8
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        let rows=arrange(width:proposal.width ?? .infinity,subviews:subviews)
        return CGSize(width:rows.map(\.width).max() ?? 0,height:rows.reduce(0) { $0+$1.height }+spacing*Double(max(0,rows.count-1)))
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        var y=bounds.minY
        for row in arrange(width:bounds.width,subviews:subviews) {
            var x=bounds.minX
            for index in row.items {
                let size=subviews[index].sizeThatFits(ProposedViewSize(width:bounds.width,height:nil))
                subviews[index].place(at:CGPoint(x:x,y:y),proposal:ProposedViewSize(width:min(size.width,bounds.width),height:size.height))
                x+=min(size.width,bounds.width)+spacing
            }
            y+=row.height+spacing
        }
    }
    private struct Row { var items:[Int]=[]; var width=0.0; var height=0.0 }
    private func arrange(width:Double,subviews:Subviews)->[Row] {
        var rows:[Row]=[Row()]
        for index in subviews.indices {
            let size=subviews[index].sizeThatFits(ProposedViewSize(width:width,height:nil)), w=min(size.width,width)
            if !rows[rows.count-1].items.isEmpty, rows[rows.count-1].width+spacing+w>width { rows.append(Row()) }
            var row=rows[rows.count-1]
            row.width+=(row.items.isEmpty ? 0 : spacing)+w; row.height=max(row.height,size.height); row.items.append(index)
            rows[rows.count-1]=row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
#Preview("Ask Nyx") { NavigationStack { GuideView(mode:.planning) }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Lookups") {
    GuideLookups(lines:["Best nights · Arches · 30 nights from Oct 9","What's up · Arches · Oct 9","Parks near · Joshua Tree · within 200 mi"]).padding().background(.black).preferredColorScheme(.dark)
}
#Preview("Records • cited first, the rest folded") {
    @Previewable @State var open=false
    let model=PlanModel()
    let texts=model.parks.prefix(5).map { park in "\(park.shortName); tonight; score 80/100 Excellent" }+["Starting park: Arches. Distances are straight-line estimates."]
    ScrollView {
        GuideRecords(all:texts.map { GuideRecord($0,parks:model.parks,tonight:{ model.tonight($0) }) },citations:[3],othersOpen:$open).padding(24)
    }.background(.black).environment(model).preferredColorScheme(.dark)
}
#Preview("Record • danger, cited, night vision") {
    let model=PlanModel()
    if let park=model.home {
        let night=model.night(park)
        let record=GuideRecord("\(park.shortName); tonight; score 80/100 Excellent",parks:model.parks,tonight:{ model.tonight($0) })
        VStack(spacing:16) {
            GuideRecordRow(number:1,record:record,night:night,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.")
            GuideRecordRow(number:2,record:record,night:night,danger:"Extreme heat. Carry water and avoid hiking after 10 a.m.",lit:true)
                .environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true))
        }.padding(24).background(.black).environment(model).preferredColorScheme(.dark)
    }
}
#Preview("Ask Nyx AX5") { NavigationStack { GuideView(mode:.planning) }.environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
