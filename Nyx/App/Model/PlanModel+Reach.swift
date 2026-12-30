import Foundation

/// What is "in reach", one rule for Tonight, Plan's best nights, the trip planner, Ask Nyx and
/// Assistive Access: the places within the one radius (`radiusMeters`) of the one starting point,
/// or of the device under Near me.
extension PlanModel {
    /// The device's location under "Near me", else the starting point.
    var reachOrigin:(latitude:Double,longitude:Double)? {
        if let lat=location.latitude, let lon=location.longitude { return (lat,lon) }
        return origin
    }
    /// Everything within `radiusMeters` (the chosen radius by default) of `reachOrigin`
    /// (`TonightReach`): from a US starting point with only US places in range, the national parks
    /// exactly as before the world catalogue; otherwise every place in range, catalogue and spots too.
    func placesInReach(radiusMeters:Double?=nil)->(places:[Park],world:Bool) {
        // Every input is read here, kept or not, so a screen still redraws when one changes (the memo is not observed).
        let key=ReachKey(latitude:location.latitude,longitude:location.longitude,origin:reachOrigin.map { [$0.latitude,$0.longitude] },
                         radius:radiusMeters ?? self.radiusMeters,catalog:catalog.count,spots:spots.map { ReachKey.Spot(id:$0.id,latitude:$0.latitude,longitude:$0.longitude) })
        if let kept=reachMemo[key] { return kept }
        let found=reach(radiusMeters:radiusMeters)
        // Two radii at most are asked for at once (the chosen one and the wider offer's); a move starts afresh.
        if reachMemo.count>=4 { reachMemo=[:] }
        reachMemo[key]=found
        return found
    }
    /// Whether a place lies within the chosen straight-line radius, ranked there or not.
    func isWithinRadius(_ park:Park)->Bool {
        guard let latitude=reachOrigin?.latitude ?? location.latitude, let longitude=reachOrigin?.longitude ?? location.longitude else { return false }
        return park.distanceMeters(latitude:latitude,longitude:longitude)<=radiusMeters
    }
    private func reach(radiusMeters:Double?)->(places:[Park],world:Bool) {
        let parks=nearby(latitude:location.latitude,longitude:location.longitude,radiusMeters:radiusMeters)
        guard !catalog.isEmpty, let from=reachOrigin else { return (parks,false) }
        let everything=places(near:from.latitude,longitude:from.longitude,radiusMeters:radiusMeters ?? self.radiusMeters)
        let places=TonightReach.candidates(parks:parks,places:everything,originInUS:USOutline.contains(latitude:from.latitude,longitude:from.longitude))
        return (places,places != parks)
    }
    /// True while the answer for the places in reach still waits on the world catalogue: until it is
    /// ready, from a starting point outside the US, or one whose reach crosses the US edge, where a
    /// place across a border (or the catalogue's kept forecasts) would change a parks-only answer a
    /// moment after it was shown, or where no national park in reach is open at night, or none is in reach at all: the
    /// catalogue's places are then the answer (`TonightReach.candidates`). Tonight and Plan's best nights show their loader meanwhile.
    var awaitingWorld:Bool {
        guard !catalogIsReady, let from=reachOrigin else { return false }
        return !USOutline.contains(latitude:from.latitude,longitude:from.longitude) || reachCrossesUSEdge(from:from) || noParkOpenAtNight(from:from)
    }
    /// True while what is in reach, or the caches behind its nights, is still to come: a screen that ranks
    /// or plans the places in reach shows its loader, never "nothing in reach".
    var awaitingReach:Bool { awaitingWorld || cachesPending }
    private func noParkOpenAtNight(from:(latitude:Double,longitude:Double))->Bool {
        nearby(latitude:from.latitude,longitude:from.longitude).allSatisfy(\.closesAtNight)
    }
    /// Whether the circle of the chosen radius around `from` leaves the US outline anywhere (a border,
    /// or a coast, which is treated alike): tested at 36 bearings on three rings, once per origin and radius.
    func reachCrossesUSEdge(from:(latitude:Double,longitude:Double))->Bool {
        let key="\(from.latitude),\(from.longitude),\(radiusMeters)"
        if let memo=edgeMemo, memo.key == key { return memo.crosses }
        let crosses=TonightReach.crossesUSEdge(latitude:from.latitude,longitude:from.longitude,radiusMeters:radiusMeters)
        edgeMemo=(key,crosses)
        return crosses
    }
    /// `places` as a screen ranks them at once: all of them, or where a radius holds hundreds (abroad)
    /// the darkest skies nearest `reachOrigin` (`TonightReach.shortlist`), never hundreds on the main thread.
    func shortlist(_ places:[Park])->[Park] {
        guard places.count>TonightReach.shortlistSize else { return places }
        let from=reachOrigin
        return TonightReach.shortlist(places,latitude:from?.latitude ?? 0,longitude:from?.longitude ?? 0)
    }
    /// Abroad, more places in reach than a shortlist holds: the clouds kept for those newly in reach,
    /// and tonight at each, worked out off the main thread (`reachPrepared`), so they can all be ranked
    /// at once. Nothing to do where the places are few.
    /// Marked ready only for the reach still asked about: a late task for an earlier one (another
    /// window's, or a page opened before the radius changed) never stands in for the current reach.
    func prepareReach(_ places:[Park]) async {
        guard places.count>TonightReach.shortlistSize else { return }
        let key=TonightReach.key(places), night=today
        await takeKeptForecasts(newIn:places)
        await prepareNights(places,count:1)
        if !Task.isCancelled, TonightReach.key(placesInReach().places)==key { reachPrepared=(key,night,places) }
    }
    /// The places whose tonight is worked out (`reachPrepared`) while that night is still tonight: nil once
    /// one of their own nights turns over (`tick`), until tonight at each is worked out again off the main
    /// thread. A sunrise elsewhere (a US park's, seen from abroad) leaves them as they are.
    var preparedReach:String? { reachPrepared.flatMap { $0.night==today ? $0.places : nil } }
    /// The places in reach as Tonight, Ask Nyx and Assistive Access rank them: all of them, so every one
    /// names the same place; nil while Tonight shows its loader: the world catalogue abroad or near a
    /// border (`awaitingWorld`), the launch's cache reads (`cachesPending`), or abroad while their tonight
    /// is still being worked out (`prepareReach`), as a shortlist's leader could give way to a place beyond it.
    var wholeReach:[Park]? {
        guard !awaitingReach else { return nil }
        let places=placesInReach().places
        return TonightReach.waits(places,prepared:preparedReach) ? nil : places
    }
    /// What a ranking of the places in reach rests on: the places, the radius, the night (`today` moves at each
    /// sunrise turnover) and the data. Nil while the places, or the caches behind their nights, are still to come.
    /// Best nights and the next meteor shower are both kept by it, so one change redoes both.
    var rankingKey:String? {
        rankingReach.map { "\($0)-\(dataRevision)-\(Int(today.timeIntervalSince1970))" }
    }
    /// The part of `rankingKey` a new forecast leaves alone: the places and the radius.
    var rankingReach:String? {
        guard !awaitingReach else { return nil }
        return "\(TonightReach.key(placesInReach().places))-\(Int(radiusMeters))"
    }
    /// Whether a forecast is old enough to say when it is from, and to refresh: older than the age at
    /// which clouds are asked for again (`ForecastReuse.clouds`), measured from `present`.
    func forecastIsStale(_ updated:Date)->Bool { present.timeIntervalSince(updated)>ForecastReuse.clouds }
}
/// What the places in reach depend on (`PlanModel.placesInReach`).
nonisolated struct ReachKey: Hashable {
    let latitude: Double?
    let longitude: Double?
    let origin: [Double]?
    let radius: Double
    let catalog: Int
    let spots: [Spot]
    struct Spot: Hashable { let id: String; let latitude: Double; let longitude: Double }
}
