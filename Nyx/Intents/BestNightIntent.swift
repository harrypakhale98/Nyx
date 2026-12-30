import AppIntents
import SwiftUI

/// "Find the best night at Joshua Tree" from Siri, Shortcuts or Spotlight: the best night in a
/// range of up to 30 nights, at one park or across the saved parks, from the on-device score (a
/// closure counting against its park, `NightPlanner.better(_:_:closures:)`).
/// Answers with a short dialog and an interactive snippet (iOS 26).
struct FindBestNightIntent: AppIntent {
    static let title: LocalizedStringResource="Find the best night"
    static let description=IntentDescription("Finds the best night ahead at a park or dark-sky place, or across your saved places, using Nyx's on-device darkness score. A closure in the last park update counts against a park. Past the forecast, a place's usual clouds count where they are known.")
    @Parameter(title:"Place",description:"Leave empty to compare your saved places.") var park: ParkEntity?
    // 30 by default, the app's best-night reach (`NightPlanner.horizon`; App Intents wants a literal), so
    // "Find the best night at Joshua Tree" names the night the park's page and Tonight name.
    @Parameter(title:"Nights",description:"How many nights ahead to look, up to 30.",default:30,inclusiveRange:(1,30)) var nights: Int
    @Parameter(title:"Starting",description:"The first night to consider. Tonight if empty.") var start: Date?
    static var parameterSummary: some ParameterSummary {
        Summary("Find the best night at \(\.$park) in the next \(\.$nights) nights") { \.$start }
    }
    init() {}
    /// Returns the moment the best night's true darkness begins (sunset where there is none), so a
    /// shortcut can put it in a calendar or a reminder.
    func perform() async throws -> some IntentResult & ReturnsValue<Date> & ProvidesDialog & ShowsSnippetIntent {
        // The chosen place, else the saved parks, else the starting park, as the other questions
        // without a park answer (`IntentPark`, which reads the night under way on the main actor).
        var sky=try await IntentSky.load(park.map { [$0.id] })
        if park == nil, sky.parks.isEmpty {
            let shared=sky.shared
            let home=try await MainActor.run { try IntentPark.resolve(nil,snapshot:shared) }
            sky=IntentSky(shared:shared,parks:[home])
        }
        guard !sky.parks.isEmpty else { throw NyxIntentError.parkNotFound }
        let now=Date.now, day=start.map { TripDay($0) }
        guard let answer=BestNightSearch.answer(parks:sky.parks,planner:sky.planner,day:day,nights:nights,now:now,closures:sky.closures) else { throw NyxIntentError.noNights }
        BestNightBrowse.reset()
        var voiceOnly=false
        if #available(iOS 27.0,*) { voiceOnly=systemContext.isVoiceOnly }
        return .result(value:BestNightSearch.value(answer),dialog:IntentDialog(stringLiteral:BestNightSearch.dialog(answer,voiceOnly:voiceOnly,named:park != nil,closure:sky.closures[answer.best.park.id],danger:sky.danger(answer.best.park))),
                       snippetIntent:BestNightSnippetIntent(parkIDs:sky.parks.map(\.id),start:start,nights:answer.count,named:park != nil))
    }
}

/// The search and its words, apart from the intent so they can be tested.
nonisolated enum BestNightSearch {
    struct Answer: Sendable {
        /// Best first, at most five, so the snippet can step through the runners-up.
        let ranked: [Night]
        let count: Int
        /// No night searched has any true darkness (not only the best): only then does the answer say so.
        let noDarkness: Bool
        var best: Night { ranked[0] }
        /// `nights`: every night searched, best first; the answer keeps the first five.
        init(nights: [Night], count: Int) {
            ranked=Array(nights.prefix(5)); self.count=count
            noDarkness=nights.allSatisfy { $0.sky.darkHours==0 }
        }
    }
    /// `closures`: each park's closure, which counts against its nights as in the trip planner
    /// (`NightPlanner.better(_:_:closures:)`), so Siri and the planner pick the same best night.
    static func answer(parks: [Park], planner: NightPlanner, from start: Date, nights: Int, now: Date, closures: [String: String] = [:]) -> Answer? {
        let count=min(NightPlanner.horizon,max(1,nights))
        let all=planner.bestNights(parks,from:start,count:count,now:now,limit:.max,closures:closures)
        return all.isEmpty ? nil : Answer(nights:all,count:count)
    }
    /// From the night of a picked day (the day as the person's calendar shows it, so a date
    /// picked at midnight or before a western park's sunrise never starts the night before),
    /// or from tonight when no day was picked.
    static func answer(parks: [Park], planner: NightPlanner, day: TripDay?, nights: Int, now: Date, closures: [String: String] = [:]) -> Answer? {
        guard let day else { return answer(parks:parks,planner:planner,from:now,nights:nights,now:now,closures:closures) }
        let count=min(NightPlanner.horizon,max(1,nights))
        let all=planner.bestNights(parks,day:DateComponents(year:day.year,month:day.month,day:day.day),count:count,now:now,limit:.max,closures:closures)
        return all.isEmpty ? nil : Answer(nights:all,count:count)
    }
    /// Each park's newest forecast: the one the widget shares, or the app's own cache.
    /// Smoke and cloud layers: the app's own cache, else what the widget was handed.
    static func details(for parks: [Park], shared: SavedSkySnapshot?) -> [String: ForecastDetail] {
        var result: [String: ForecastDetail]=[:]
        for park in parks { result[park.id]=CacheDirectory.read(ForecastDetail.self,name:"detail-\(park.id)") ?? ours(park,shared)?.details?[park.id] }
        return result
    }
    /// The widgets' copy, where it was made for the park's own forecast point: after an update that moved the
    /// point, what it still holds is a forecast for somewhere else (`ForecastPoints`).
    private static func ours(_ park: Park, _ shared: SavedSkySnapshot?) -> SavedSkySnapshot? {
        let copy=shared?.parks.first { $0.id == park.id }
        // It carries forecasts for parks it does not name (the ones not saved): for a park whose point moved,
        // a copy from before version 6 was made for the old point.
        if copy == nil, let shared, shared.version < 6, ForecastPoints.movedBeforeLedger.contains(park.id) { return nil }
        return ForecastPoints.sharesPoint(park,with:copy) ? shared : nil
    }
    static func forecasts(for parks: [Park], shared: SavedSkySnapshot?) -> [String: Forecast] {
        var result: [String: Forecast]=[:]
        for park in parks {
            // The name the forecast client writes: "weather-jotr" for a park, no colon for a place abroad or a spot.
            let candidates=[ours(park,shared)?.forecasts[park.id],CacheDirectory.read(Forecast.self,name:SpotForecast.cacheName(park.id))].compactMap { $0 }
            result[park.id]=candidates.max { $0.updated<$1.updated }
        }
        return result
    }
    /// The intent's value: when the best night's true darkness begins, or its sunset (or evening)
    /// where the Sun never goes far enough down.
    static func value(_ answer: Answer) -> Date {
        let sky=answer.best.sky
        return sky.darkStart ?? sky.sunset ?? sky.evening
    }
    /// Whether the answer is called the best. Not where the person named no place (`named`) and every place searched
    /// closes to the public every night, which is the only time such a park leads: then the day, the place and the score stand alone.
    static func recommends(_ answer: Answer, named: Bool) -> Bool { named || BestNightsInReach.isRecommended(answer.best) }
    /// The full answer names the night, the score and what it rests on. Voice-only (iOS 27, no
    /// screen in view) keeps the night, the score and the one caveat that matters. At a place the Park
    /// Service does not run, it ends by saying Nyx cannot check closures there. `closure`: the best
    /// night's park's closure, said first.
    static func dialog(_ answer: Answer, voiceOnly: Bool, named: Bool = true, closure: String? = nil, danger: String? = nil) -> String {
        ClosureLine.around(answer.best.spokenSummary(.siriBest(count:answer.count,voiceOnly:voiceOnly,noDarkness:answer.noDarkness,recommended:recommends(answer,named:named))),park:answer.best.park,closure:closure,danger:danger)
    }
}

/// Which of the ranked nights the snippet shows; "Next best" steps through them. Kept in the
/// app's defaults because the snippet is rebuilt from its intent after every button.
nonisolated enum BestNightBrowse {
    static let key="bestNightSnippetRank"
    static func reset(_ defaults: UserDefaults = .standard) { defaults.set(0,forKey:key) }
    static func rank(_ defaults: UserDefaults = .standard) -> Int { defaults.integer(forKey:key) }
    static func advance(count: Int, _ defaults: UserDefaults = .standard) { defaults.set(count>0 ? (rank(defaults)+1)%count : 0,forKey:key) }
}

/// The interactive result card: the night, its score and Moon, with "Next best" and "Open in Nyx".
struct BestNightSnippetIntent: SnippetIntent {
    static let title: LocalizedStringResource="Best night"
    static let isDiscoverable=false
    @Parameter(title:"Parks") var parkIDs: [String]
    @Parameter(title:"Starting") var start: Date?
    @Parameter(title:"Nights") var nights: Int
    /// The person named the place asked about (`BestNightSearch.recommends`); else it came from the saved ones.
    @Parameter(title:"Place",default:true) var named: Bool
    init() {}
    init(parkIDs: [String], start: Date?, nights: Int, named: Bool) { self.parkIDs=parkIDs; self.start=start; self.nights=nights; self.named=named }
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        // The places the answer was about, resolved as they were for it.
        let sky=try await IntentSky.load(parkIDs)
        let now=Date.now
        // Nothing left to show (the nights have passed since Siri first answered): a calm card that
        // says so and offers Nyx, never an empty one.
        guard let answer=BestNightSearch.answer(parks:sky.parks,planner:sky.planner,day:start.map { TripDay($0) },nights:nights,now:now,closures:sky.closures) else {
            return .result(view:BestNightEmptySnippetView(parkID:sky.parks.count==1 ? sky.parks.first?.id : nil))
        }
        let rank=min(BestNightBrowse.rank(),answer.ranked.count-1)
        let night=answer.ranked[rank]
        // "Follow this night" where Live Activities are on and the night is still ahead.
        let follow: Bool?=FieldActivities.enabled && !FieldNight.isOver(night.sky,at:now) ? FieldActivities.isFollowing(park:night.park,night:night.id) : nil
        return .result(view:BestNightSnippetView(night:night,rank:rank,total:answer.ranked.count,nights:answer.count,following:follow,
                                                 closure:sky.closures[night.park.id],danger:sky.danger(night.park),recommended:BestNightSearch.recommends(answer,named:named)))
    }
}
/// "Next best": steps the snippet to the next of the ranked nights, then back to the best.
struct NextBestNightIntent: AppIntent {
    static let title: LocalizedStringResource="Show the next best night"
    static let isDiscoverable=false
    @Parameter(title:"Count") var count: Int
    init() {}
    init(count: Int) { self.count=count }
    func perform() async throws -> some IntentResult {
        BestNightBrowse.advance(count:count)
        BestNightSnippetIntent.reload()
        return .result()
    }
}

struct BestNightSnippetView: View {
    let night: Night
    let rank: Int
    let total: Int
    let nights: Int
    /// Whether this night is followed on the Lock Screen; nil where following is not offered.
    var following: Bool?=nil
    /// The shown night's park's closure, as the spoken answer says it first.
    var closure: String?=nil
    /// That park's danger alert, where no closure stands.
    var danger: String?=nil
    /// The heading calls these the best nights; false leaves it out (`BestNightSearch.recommends`).
    var recommended=true
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    /// The hero numeral follows Dynamic Type, held to a size the card can carry.
    @ScaledMetric(relativeTo:.largeTitle) private var numeral=56.0
    /// The app's night look, so a night-vision evening is not lit up by a white card.
    private var palette: NyxPalette { NightLook(contrast:contrast,legibility:legibility).palette }
    /// How much the card holds. It stays within `SnippetHeight.limit`, so what matters least gives way first:
    /// following the night and its usual clouds, then the Moon's line and the runners-up. A closure or danger
    /// alert, the score with what it rests on, that a park takes a boat or plane and the way into Nyx stay;
    /// beside a long closure, the numeral gives up its size before the words give up theirs.
    private enum Detail { case full, brief, spare, tight }
    var body: some View {
        SnippetHeight {
            // Only where even that is too tall does the text itself step down, whole rather than cut off; Siri
            // says it all, and Nyx shows it at the reader's own size.
            ViewThatFits(in:.vertical) {
                card(.full); card(.brief); card(.spare)
                card(.tight)
                card(.tight).dynamicTypeSize(...DynamicTypeSize.accessibility3)
                card(.tight).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                card(.tight).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                card(.tight).dynamicTypeSize(...DynamicTypeSize.large)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .foregroundStyle(palette.ink)
            .padding(18)
        }
        .background(palette.snippetBackground,in:RoundedRectangle(cornerRadius:NyxMetrics.controlRadius))
        .environment(\.nyx,palette)
        .modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red))
        .environment(\.colorScheme,.dark)
    }
    private func card(_ detail:Detail)->some View {
        VStack(alignment:.leading,spacing:detail == .full ? 14 : detail == .tight ? 8 : 10) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:3) {
                    if recommended {
                        Text(rank==0 ? "Best of the next \(nights) nights" : "Number \(rank+1) of the next \(nights) nights")
                            .textCase(Lettering.spaced ? .uppercase : nil).font(.caption2.weight(.medium)).tracking(Lettering.spaced ? 1.4 : 0).foregroundStyle(palette.muted)
                    }
                    Text(night.park.shortName).font(.system(.title3,design:.serif))
                    Text(night.park.programDate(night.park.isoDay(night.id))).font(.subheadline).foregroundStyle(palette.muted)
                }
                Spacer(minLength:8)
                MoonDisc(illumination:night.sky.moon.illumination,waxing:night.sky.moon.waxing,southern:night.park.latitude<0)
                    .frame(width:44,height:44).accessibilityIgnoresInvertColors()
                    // Heard once: the Moon's line below says the same, where the card has room for it.
                    .accessibilityHidden(detail == .full || detail == .brief)
            }
            // A closure is the one line that must never be lost: beside the score, as on the park's page.
            SnippetAccessLines(lines:AccessLine.lines(night.park,closure:closure,danger:danger),font:.subheadline)
            HStack(alignment:.firstTextBaseline,spacing:10) {
                Text("\(night.score.value)").scoreNumeral(size:detail == .tight ? 40 : min(numeral,76),accent:palette.accent)
                VStack(alignment:.leading,spacing:2) {
                    Text(night.score.band.label).bandWord(.headline,ink:palette.ink)
                    Text(night.standaloneBasisLabel ?? String(localized:"Cloud forecast included")).font(.caption).foregroundStyle(palette.muted)
                }
            }
            .accessibilityElement(children:.combine)
            VStack(alignment:.leading,spacing:6) {
                if detail == .full, let typical=night.typicalClouds { Text(typical).fixedSize(horizontal:false,vertical:true) }
                // A place the Park Service does not run: Nyx cannot see its closures, and says so instead.
                if let unknown=ClosureLine.unknown(night.park) {
                    if detail == .full || detail == .brief { Text("\(night.sky.moon.name), \(Percent.text(night.sky.moon.percentLit)) lit") }
                    Text(unknown).fixedSize(horizontal:false,vertical:true)
                } else if detail == .full || detail == .brief {
                    Text("\(night.sky.moon.name), \(Percent.text(night.sky.moon.percentLit)) lit. Confirm conditions and park access before you go.").fixedSize(horizontal:false,vertical:true)
                }
                SnippetReachLine(park:night.park).foregroundStyle(palette.ink)
            }.font(.caption).foregroundStyle(palette.muted)
            HStack(spacing:10) {
                if total>1, detail == .full || detail == .brief {
                    // Not "best" beside a night the card does not call best (a park that closes every night).
                    Button(intent:NextBestNightIntent(count:total)) { Label(BestNightsInReach.isRecommended(night) ? "Next best" : "Next",systemImage:"arrow.forward") }
                        .accessibilityInputLabels([Text("Next best"),Text("Next")])
                }
                // The park on the night the card names, not tonight.
                Button(intent:OpenParkNightIntent(park:night.park,night:night.id)) { Label("Open in Nyx",systemImage:"arrow.up.forward.app") }
            }
            .buttonStyle(.bordered).tint(palette.ink).font(.subheadline)
            if detail == .full, let following {
                // Puts the night on the Lock Screen before its sunset, with no need to open Nyx; the
                // same place stops following. Two intents, so a repeated tap never undoes itself.
                Group {
                    if following {
                        Button(intent:UnfollowNightIntent(park:ParkEntity(night.park),night:night.id)) { Label("Following. Stop",systemImage:"moon.stars.fill") }
                            .accessibilityLabel("Stop following this night")
                            .accessibilityHint("Removes the night from your Lock Screen.")
                            // The app's names for it (`FollowNightButton`), and what the button shows.
                            .accessibilityInputLabels([Text("Stop following"),Text("Unfollow"),Text("Following. Stop")])
                    } else {
                        Button(intent:FollowNightIntent(park:ParkEntity(night.park),night:night.id)) { Label("Follow this night",systemImage:"moon.stars") }
                            .accessibilityLabel("Follow this night")
                            .accessibilityHint("Puts the night's countdown on your Lock Screen before sunset.")
                            .accessibilityInputLabels([Text("Follow this night"),Text("Follow")])
                    }
                }
                .buttonStyle(.bordered).tint(palette.ink).font(.subheadline)
            }
        }
    }
}
/// Holds a Siri card to one height, whatever it is offered, so the system never cuts it off.
nonisolated struct SnippetHeight: Layout {
    static let limit=340.0
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width:proposal.width,height:Self.limit)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at:bounds.origin,proposal:ProposedViewSize(width:bounds.width,height:Self.limit))
    }
}

/// The best-night card when there is no night to show: what happened, in the app's words, and a
/// way into Nyx (the park, when there was one, else Tonight). Drawn in the app's night look.
struct BestNightEmptySnippetView: View {
    var parkID: String?=nil
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var legibility
    private var palette: NyxPalette { NightLook(contrast:contrast,legibility:legibility).palette }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Image(systemName:"moon.stars").foregroundStyle(palette.ink).accessibilityHidden(true)
                Text("No night to show").font(.system(.headline,design:.serif))
            }
            Text("Nyx could not find those nights. They may have passed; ask again for the nights ahead.")
                .font(.subheadline).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
            Button(intent:OpenTonightParkIntent(parkID:parkID)) { Label("Open in Nyx",systemImage:"arrow.up.forward.app") }
                .buttonStyle(.bordered).tint(palette.ink).font(.subheadline)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .foregroundStyle(palette.ink)
        .padding(18)
        .background(palette.snippetBackground,in:RoundedRectangle(cornerRadius:NyxMetrics.controlRadius))
        .environment(\.nyx,palette)
        .modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red))
        .environment(\.colorScheme,.dark)
    }
}
/// Siri's card for a park's best night in the next thirty, with no forecast.
@MainActor @ViewBuilder private func previewBestNight(_ id:String,danger:String?=nil,named:Bool=true)->some View {
    if let park=try? ParkData.load().first(where:{ $0.id==id }), let answer=BestNightSearch.answer(parks:[park],planner:NightPlanner(forecasts:[:],details:[:]),from:.now,nights:30,now:.now) {
        ScrollView { BestNightSnippetView(night:answer.best,rank:0,total:answer.ranked.count,nights:answer.count,following:false,danger:danger,recommended:BestNightSearch.recommends(answer,named:named)).padding() }
    }
}
#Preview("Best night") { previewBestNight("jotr") }
#Preview("Best night, only a park that closes at night saved") { previewBestNight("whsa",named:false) }
#Preview("Best night, by boat or plane") { previewBestNight("drto") }
#Preview("Best night, by boat or plane, AX5") { previewBestNight("drto",danger:"Extreme Heat Warning").dynamicTypeSize(.accessibility5) }
#Preview("Best night, nothing to show") {
    BestNightEmptySnippetView().padding()
}
