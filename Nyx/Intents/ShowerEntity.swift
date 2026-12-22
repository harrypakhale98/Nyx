import AppIntents
import Foundation

/// A meteor shower, for a question that names one: "Where should I watch the Geminids in Nyx?" One entity for Siri and
/// Shortcuts on iPhone, iPad, Apple Watch and Vision Pro, so a shower means the same thing on each. Its identifier is
/// the International Meteor Organization's code ("GEM"), which a saved shortcut keeps: never renumber or translate it.
struct ShowerEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Meteor shower")
    static let defaultQuery = ShowerQuery()
    let id: String
    /// Its name in the app's language.
    let name: String
    /// The night of its next peak, on this device's clock: a place far from here may date it a night apart.
    let peak: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(peak)", image: .init(systemName: "sparkle")) }
    init(_ coming: ShowerPlanner.Return, now: Date, zone: TimeZone = .current) { id = coming.shower.code; name = coming.shower.localizedName; peak = coming.day(in: zone, now: now) }
}
/// The choices are the planner's own (`ShowerPlanner.returns`): every notable shower's next return, the soonest first.
/// A weaker one is not offered, since Nyx plans no night for it.
struct ShowerQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ShowerEntity] { Self.choices(at: .now).filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [ShowerEntity] { Self.choices(at: .now) }
    func entities(matching string: String) async throws -> [ShowerEntity] { Self.choices(matching: string, at: .now) }
    nonisolated static func choices(at now: Date) -> [ShowerEntity] { ShowerPlanner.returns(at: now).map { ShowerEntity($0, now: now) } }
    nonisolated static func choices(matching text: String, at now: Date) -> [ShowerEntity] {
        let named = Set(ShowerPlanner.named(text).map(\.code))
        return choices(at: now).filter { named.contains($0.id) }
    }
}
/// What Siri and Shortcuts say when they cannot answer about a shower: one a saved shortcut names that Nyx no longer
/// plans for, or a table that cannot be read.
enum ShowerIntentError: Error, CustomLocalizedStringResourceConvertible {
    case showerNotFound
    var localizedStringResource: LocalizedStringResource { "That meteor shower could not be found in Nyx." }
}
