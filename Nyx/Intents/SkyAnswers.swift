import Foundation

// The words of "When is it dark tonight?", "What's up tonight?" and "Where should I watch the next meteor shower?", one set for every device that
// answers them: the iPhone's and iPad's intents (TonightIntents.swift), Apple Watch's and Vision Pro's. Pure: the
// intents find the place, its night and its closure; these say them.

/// The dark window in words, apart from the intent so it can be tested.
nonisolated enum DarkWindowAnswer {
    /// "True darkness tonight at Joshua Tree: from 7:42 PM to 5:10 AM. Sunset is at 6:14 PM."
    /// Voice-only (iOS or visionOS 27, no screen in view) keeps the window alone. Times are the park's; when
    /// they are not this device's, the answer names the park's time zone. A sentence that ends in a time
    /// is closed here, not in the catalog: "5:10 a.m." takes no second period, "05:10" takes one.
    /// `words` and `clock` are for tests: another language's catalog, another region's times.
    static func dialog(park: Park, sky: SkyConditions, closure: String?, danger: String?=nil, voiceOnly: Bool, device: TimeZone = .current,
                       words: Bundle = .main, clock: ((Date) -> String)? = nil) -> String {
        let time=clock ?? { park.time($0) }
        var sentences: [String]=[]
        if sky.darkHours>0, let start=sky.darkStart, let end=sky.darkEnd {
            if voiceOnly {
                sentences=[Sentences.end(String(localized:"Tonight at \(park.shortName): true darkness from \(time(start)) to \(time(end))",bundle:words))]
            } else {
                sentences=[Sentences.end(String(localized:"True darkness tonight at \(park.shortName): from \(time(start)) to \(time(end))",bundle:words))]
                if let sunset=sky.sunset { sentences.append(Sentences.end(String(localized:"Sunset is at \(time(sunset))",bundle:words))) }
            }
            sentences.append(zoneNote(park:park,at:start,device:device))
        } else {
            sentences=[String(localized:"\(park.shortName) has no true darkness tonight at this latitude.",bundle:words)]
            if !voiceOnly {
                if let sunset=sky.sunset, let sunrise=sky.sunrise {
                    sentences.append(Sentences.end(String(localized:"The sky stays in twilight from sunset at \(time(sunset)) to sunrise at \(time(sunrise))",bundle:words)))
                    sentences.append(zoneNote(park:park,at:sunset,device:device))
                } else if sky.state == .polarDay {
                    sentences.append(String(localized:"The Sun stays up all night.",bundle:words))
                }
            }
        }
        return ClosureLine.around(Sentences.join(sentences),park:park,closure:closure,danger:danger)
    }
    /// "Times in Pacific Time." only when the park's clock differs from this device's: the note every
    /// surface sets under park-local times, as a sentence.
    static func zoneNote(park: Park, at date: Date, device: TimeZone) -> String {
        ZoneNote.sentence(park,at:date,device:device)
    }
}

// MARK: What's up

/// What's up in a few spoken sentences, apart from the intent so it can be tested.
nonisolated enum WhatsUpAnswer {
    static let limit=3
    static func dialog(_ whatsUp: WhatsUp, park: Park, closure: String?, danger: String?=nil, voiceOnly: Bool, device: TimeZone = .current) -> String {
        let lines=whatsUp.items.prefix(limit).map { line($0,core:whatsUp.coreNight,park:park,voiceOnly:voiceOnly) }
        // Its own sentence, closed as the language closes one ("今夜の…。").
        let lead=String(localized:"Tonight at \(park.shortName).")
        let zone=DarkWindowAnswer.zoneNote(park:park,at:whatsUp.coreNight.highest,device:device)
        return ClosureLine.around(Sentences.join([lead]+lines+[zone]),park:park,closure:closure,danger:danger)
    }
    /// One item, briefly: the core's dark hours, a shower's rate, a planet's times. The panel's
    /// longer notes (the published rate, the Moon's share of the core's hours) stay in the app.
    static func line(_ item: WhatsUp.Item, core: SkyAlmanac.CoreNight, park: Park, voiceOnly: Bool) -> String {
        switch item.kind {
        case .core:
            // Closed here, not in the catalog: a time that ends in "p.m." takes no second period.
            if item.timed, let dark=core.dark { return Sentences.end(String(localized:"Milky Way core: up in true darkness from \(park.time(dark.start)) to \(park.time(dark.end))")) }
            return item.value.map { Sentences.end(String(localized:"\(item.title): \($0)")) } ?? item.spoken
        case .meteors:
            guard let note=item.note, let value=item.value else { return item.spoken }
            return Sentences.end(String(localized:"\(Phrase.clauses([item.title,note])): \(value)"))
        case .planet:
            // The value may be a time ("Until 9:04 p.m."), so the sentence is closed here.
            guard voiceOnly, let note=item.note, let value=item.value else { return item.spoken }
            return Sentences.end(String(localized:"\(Phrase.clauses([item.title,note])): \(value)"))
        case .eclipse, .aurora, .pairing, .moon, .planetBest, .season, .gegenschein, .deepSky:
            return item.spoken
        }
    }
}

// MARK: The next meteor shower

/// "Where should I watch the next meteor shower?" in words, apart from the intents so it can be tested:
/// `ShowerPlan.answer`, with the park's closing, closure or danger alert first.
nonisolated enum NextShowerAnswer {
    /// The scope of an answer that weighed every national park: Vision Pro's Siri always, Ask Nyx with no starting point.
    static var amongParks: String { String(localized: "Among the U.S. national parks.", comment: "After the next meteor shower, in Ask Nyx and from Siri on Vision Pro: which places Nyx chose from.") }
    /// `later`: the first later shower with somewhere to go, where `plan` has nowhere (`ShowerPlanner.later`); said after the answer.
    /// `scope`: which places were weighed, as a sentence of its own after the answer ("Among your saved places."), or
    /// why there were none. Left out with only a date to give (`ShowerPlan.State.quiet` and no `later`), which rests on no place.
    /// `unchecked`: why that place's closures are not known (`ScoreInputs.uncheckedNote`), asked of the place the plan picked and
    /// dropped beside a closure or danger alert, as in `TonightAnswer`. `clouds`: as in `ShowerPlan.answer`.
    static func dialog(_ plan: ShowerPlan, later: ShowerPlan? = nil, scope: String? = nil, unchecked: (ShowerPlan.Row)->String? = { _ in nil }, clouds: String? = nil, voiceOnly: Bool, forecastsOn: Bool = true, device: TimeZone = .current) -> String {
        let next=later.map { after($0,unchecked:unchecked) } ?? ""
        let body=Sentences.join([plan.answer(voiceOnly:voiceOnly,forecastsOn:forecastsOn,device:device,clouds:clouds),next,plan.state == .quiet && next.isEmpty ? "" : scope ?? ""])
        // The answer's own place, and only that one, has access to speak of first.
        guard let row=plan.rows.first else { return body }
        // With a later place, the first is a park that closes every night: whether its closures are known no longer matters, the later one's do.
        let unknown=row.closure == nil && row.danger == nil && next.isEmpty ? unchecked(row) ?? "" : ""
        return ClosureLine.around(Sentences.join([body,unknown]),park:row.park,closure:row.closure,danger:row.danger)
    }
    /// The later shower's sentence with its score, then what stands about getting in there. After it and never before the answer, where
    /// a closure would read as the first shower's.
    private static func after(_ later: ShowerPlan, unchecked: (ShowerPlan.Row)->String?) -> String {
        guard let row=later.recommended, let answer=later.laterAnswer() else { return "" }
        let access=ClosureLine.sentence(for:row.park,closure:row.closure,danger:row.danger) ?? unchecked(row) ?? ""
        return Sentences.join([answer,access,ClosureLine.unknown(row.park) ?? ""])
    }
    /// "Among your saved places.": said on every device that weighs only those, with a screen in view or not.
    static var amongSaved: String { Sentences.end(ShowerPlan.amongSaved) }
}

extension ClosureLine {
    /// Every other spoken answer about a place, as to closures: that the park closes every night, where
    /// it does, and a park's closure first; at a place
    /// the Park Service does not run, a last sentence that says Nyx cannot know its closures
    /// (`ClosureLine.unknown`), so silence never reads as "nothing is closed". Where no closure stands,
    /// the park's danger alert takes its place ("Safety alert: …", `DangerLine`), as in `TonightAnswer`.
    nonisolated static func around(_ body:String,park:Park,closure:String?,danger:String?=nil)->String {
        first(Sentences.join([body,unknown(park) ?? ""]),park:park,closure:closure,danger:danger)
    }
}
