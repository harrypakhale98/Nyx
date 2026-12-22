import Foundation

/// The places in reach where an answer is made away from the app's screens: Siri, with no model at hand, and Ask Nyx's
/// shower tool. The same places, in the same order, that Plan's best nights and the next meteor shower rank from there
/// (`PlanModel.placesInReach`, `shortlist`); `NextShowerTests` holds the two together.
nonisolated struct PlacesInReach: Sendable {
    let places: [Park]
    /// The starting point's name: "Chicago", or a park's or saved spot's. Nil for the device's own location.
    let origin: String?
    let radiusMeters: Double

    init(places: [Park], origin: String?, radiusMeters: Double) { self.places=places; self.origin=origin; self.radiusMeters=radiusMeters }
    /// From what the app keeps: the starting point, the radius and the followed spots as it last wrote them. "Near me"
    /// is a location Nyx never stores, so Siri measures from the starting point, and says so (`scope`).
    init(snapshot: SavedSkySnapshot?, defaults: UserDefaults = .standard) throws {
        let parks=try ParkData.load(), radius=SearchRadius.meters(defaults)
        let town=defaults.data(forKey:"homePlace").flatMap { try? JSONDecoder().decode(StartingPlace.self,from:$0) }
        let home=ParkLibrary.place(defaults.string(forKey:"homePark") ?? Park.defaultID,snapshot:snapshot) ?? parks.first
        guard let start=town.map({ (name:$0.name,latitude:$0.latitude,longitude:$0.longitude) }) ?? home.map({ (name:$0.shortName,latitude:$0.latitude,longitude:$0.longitude) }) else { throw NyxIntentError.parkNotFound }
        // The world catalogue is read once per process and kept.
        let world=PlaceCatalog.bundled(excluding:Set(parks.map(\.id))).nearby(latitude:start.latitude,longitude:start.longitude,radiusMeters:radius)
        self.init(places:Self.around(latitude:start.latitude,longitude:start.longitude,radiusMeters:radius,parks:parks,others:ParkLibrary.spots(in:snapshot)+world),
                  origin:start.name,radiusMeters:radius)
    }
    /// Tonight's rule for a circle (`TonightReach.candidates`), and its shortlist where a radius abroad holds hundreds.
    /// `others`: the saved spots and the world catalogue's places, inside the circle or not.
    static func around(latitude: Double, longitude: Double, radiusMeters: Double, parks: [Park], others: [Park]) -> [Park] {
        func near(_ places: [Park]) -> [(place: Park, distance: Double)] {
            places.map { ($0,$0.distanceMeters(latitude:latitude,longitude:longitude)) }.filter { $0.1<=radiusMeters }
        }
        let curated=near(parks)
        var seen=Set<String>()
        let every=(curated+near(others)).filter { seen.insert($0.place.id).inserted }.sorted { ($0.distance,$0.place.id)<($1.distance,$1.place.id) }
        let found=TonightReach.candidates(parks:curated.map(\.place),places:every.map(\.place),originInUS:USOutline.contains(latitude:latitude,longitude:longitude))
        return found.count>TonightReach.shortlistSize ? TonightReach.shortlist(found,latitude:latitude,longitude:longitude) : found
    }
    /// Which places were weighed, as a sentence after the answer: "Among places within 200 mi of Chicago, straight-line."
    /// With no place in reach it is the answer's reason instead. Always said, with a screen in view or not: Siri measures from
    /// the starting point and not from where the person is, and only this sentence says so.
    func scope() -> String? {
        if !places.isEmpty {
            let radius=SearchRadius.label(radiusMeters)
            guard let origin else { return String(localized:"Among places within \(radius) of you, straight-line.",comment:"Shown in Ask Nyx after the next meteor shower: which places Nyx chose from, measured from the device's location. A distance: \"Among places within 200 mi of you, straight-line.\" Straight-line: as the crow flies, never a driving distance.") }
            return String(localized:"Among places within \(radius) of \(origin), straight-line.",comment:"Said by Siri after the place to watch the next meteor shower, and shown in Ask Nyx: which places Nyx chose from. A distance and a town or park: \"Among places within 200 mi of Chicago, straight-line.\" Straight-line: as the crow flies, never a driving distance.")
        }
        let system=SearchRadius.System()
        guard let origin else { return String(localized:"No parks or dark-sky places fall inside this radius. Widen it or choose a different starting point.") }
        return NightLookup.noneWithin(Int((radiusMeters/system.meters).rounded()),of:origin,system:system)
    }
}
