import AppIntents
import Foundation

/// "Where should I watch the next meteor shower in Nyx?" on the wrist: one place and one night, among the places
/// Tonight weighs here (`WatchSky.choice`: the saved ones, unless one is kept on this watch), worked out on the watch from
/// what the iPhone last sent, in the iPhone's words (`NextShowerAnswer`).
struct WristNextShowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Next meteor shower"
    static let description = IntentDescription("Finds the place and night to watch the next notable meteor shower among your saved places, ranked by darkness score, or says when the next one peaks. Leave the shower empty for the next one.")
    @Parameter(title: "Meteor shower", description: "Leave empty for the next notable one.") var shower: ShowerEntity?
    static var parameterSummary: some ParameterSummary { Summary("Next meteor shower: \(\.$shower)") }
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let dialog = WristShowerAnswer.dialog(only: shower?.id, now: .now, voiceOnly: voiceOnly) else { throw ShowerIntentError.showerNotFound }
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

/// The spoken answer apart from the intent.
nonisolated enum WristShowerAnswer {
    /// Nil only where `only` names no notable shower, or the shower table cannot be read.
    static func dialog(only: String?, now: Date, voiceOnly: Bool, device: TimeZone = .current) -> String? {
        dialog(in: (try? ParkData.load()) ?? [], context: WatchSky.readContext(), pinned: WatchSky.pinnedPark, only: only, now: now, voiceOnly: voiceOnly, device: device)
    }
    static func dialog(in parks: [Park], context: WatchContext?, pinned: String?, only: String? = nil, now: Date, voiceOnly: Bool, device: TimeZone = .current) -> String? {
        plan(in: parks, context: context, pinned: pinned, only: only, now: now).map { found in
            let night = found.plan.rows.first?.night, why = voiceOnly ? nil : night.flatMap { missingClouds($0, context: context, now: now) }
            // A full forecast says when the iPhone sent it, as tonight's score does.
            let clouds = night.flatMap { $0.score.hasForecast ? WristTonightAnswer.clouds($0, context: context, now: now) : nil }
            return NextShowerAnswer.dialog(found.plan, scope: Sentences.join([why ?? "", scope(found.rule, voiceOnly: voiceOnly) ?? ""]),
                                           unchecked: { WatchContext.alertsNote($0.park, from: context) }, clouds: clouds, voiceOnly: voiceOnly, device: device)
        }
    }
    /// The plan the wrist answers with, Siri and the week page's row alike: among the places Tonight weighs here
    /// (`WatchSky.choice`), with the closures and danger alerts the iPhone last sent, each night scored on the watch from
    /// what it sent (`WatchSky.night`). `night`: a night already worked out, where the caller keeps them (`WatchStore`).
    /// `rule`: why those places, for `scope`.
    static func plan(in parks: [Park], context: WatchContext?, pinned: String?, only: String? = nil, now: Date) -> (plan: ShowerPlan, rule: WatchSky.Rule?)? {
        plan(in: parks, context: context, pinned: pinned, only: only, now: now) { park, evening in
            WatchSky.night(park, evening: evening, forecast: context?.cloudForecasts[park.id], detail: context?.forecastDetails[park.id], now: now, climate: context?.climate ?? .shared)
        }
    }
    static func plan(in parks: [Park], context: WatchContext?, pinned: String?, only: String? = nil, now: Date,
                     night: (Park, Date) -> Night) -> (plan: ShowerPlan, rule: WatchSky.Rule?)? {
        let choice = WatchSky.choice(in: parks, context: context, pinned: pinned, now: now)
        let dangers = Dictionary(choice.parks.compactMap { park in context?.danger(park).map { (park.id, $0) } }, uniquingKeysWith: { first, _ in first })
        return ShowerPlanner.plan(choice.parks, at: now, closures: context?.closures ?? [:], dangers: dangers, only: only, night: night).map { ($0, choice.rule) }
    }
    /// Why a night a forecast should reach has none on the wrist, where asking again would not help ("Cloud forecasts
    /// are off …", or a place left out of what the iPhone could send, `CloudSource.dropped`), as tonight's score says it
    /// (`WristTonightAnswer.clouds`). Siri's answer and the week page's row.
    static func missingClouds(_ night: Night, context: WatchContext?, now: Date) -> String? {
        guard !night.score.hasForecast, !night.beyondForecast else { return nil }
        let source = WatchSky.cloudSource(night.park, context: context, now: now)
        return source.explainsItself ? source.line(for: night.park) : nil
    }
    /// Which places were weighed. The saved ones are always said. With none saved it was one place, which the answer
    /// names: with a screen in view, why that one (`WatchSky.caption`); with no place at all, how to choose one.
    static func scope(_ rule: WatchSky.Rule?, voiceOnly: Bool) -> String? {
        switch rule {
        case .saved: NextShowerAnswer.amongSaved
        case .iPhoneTonight, .start: voiceOnly ? nil : WatchSky.caption(rule).map(Sentences.end)
        case .pinned: nil
        case nil: WristTonightAnswer.noPlace
        }
    }
}
