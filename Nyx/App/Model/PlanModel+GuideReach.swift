import Foundation

extension PlanModel {
    /// The places in reach for Ask Nyx's shower tool (`NightLookup.reach`): the ones the Shower page ranks, and where they are
    /// measured from. Nil while they are still to come (the launch's cache reads, the world catalogue near a border or abroad).
    var guideReach: PlacesInReach? {
        guard !cachesPending, !awaitingWorld else { return nil }
        return PlacesInReach(places:shortlist(placesInReach().places),origin:location.latitude == nil ? originName : nil,radiusMeters:radiusMeters)
    }
}
