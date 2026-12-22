import AppIntents
import Foundation

/// "Where should I watch the next meteor shower?" One place and one night, from the places in reach of the starting
/// point (`PlacesInReach`), ranked as Nyx's own page ranks them (`ShowerPlanner`), with nothing asked of the network. Names a
/// shower and its next return answers, however far off; leave it empty for the next one worth a plan.
struct NextMeteorShowerIntent: AppIntent {
    static let title: LocalizedStringResource="Next meteor shower"
    static let description=IntentDescription("Finds the place and night to watch the next notable meteor shower among the places within your radius of your starting point, ranked by darkness score, or says when the next one peaks. Leave the shower empty for the next one.")
    @Parameter(title:"Meteor shower",description:"Leave empty for the next notable one.") var shower: ShowerEntity?
    static var parameterSummary: some ParameterSummary { Summary("Next meteor shower: \(\.$shower)") }
    init() {}
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let shared=await SharedSettings.load()
        let reach=try PlacesInReach(snapshot:shared)
        let sky=IntentSky(shared:shared,parks:reach.places)
        let dangers=Dictionary(reach.places.compactMap { park in sky.danger(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
        guard let plan=sky.planner.nextShower(among:reach.places,now:.now,closures:sky.closures,dangers:dangers,only:shower?.id) else { throw ShowerIntentError.showerNotFound }
        let later=sky.planner.laterShower(after:plan,among:reach.places,closures:sky.closures,dangers:dangers)
        var voiceOnly=false
        if #available(iOS 27.0,*) { voiceOnly=systemContext.isVoiceOnly }
        return .result(dialog:IntentDialog(stringLiteral:NextShowerAnswer.dialog(plan,later:later,scope:reach.scope(),unchecked:{ sky.inputs($0.park).uncheckedNote($0.park,closure:$0.closure) },voiceOnly:voiceOnly,forecastsOn:NetworkService.forecasts.isOn())))
    }
}
