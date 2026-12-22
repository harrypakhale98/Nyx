import Foundation

/// Keeps watch on the nights kept as going. Every run that publishes (Nyx opening, a background
/// refresh when iOS allows one) scores each night still ahead again from what Nyx has, says a clear
/// fall once in a local notification with the better choice when there is one, and keeps one
/// "time to leave" reminder for each night with a drive time. iOS decides when a background refresh
/// runs, so nothing here is promised to arrive at a given hour; the Tonight card says what Nyx knows
/// whenever it is opened. Only with reminders switched on, and only on this iPhone.
@MainActor enum GoingWatch {
    static let prefix="nyx-going-"
    /// The leave reminder comes this long before the time to leave.
    static let leaveWarning: TimeInterval=30*60
    /// The better choice for a night: the same place two nights either side (none already past),
    /// or a place within about 100 miles that same night.
    static func alternative(_ model: PlanModel, night: Night) -> GoingCheck.Alternative? {
        let park=night.park, tonight=model.tonight(park)
        let first=max(tonight,park.date(night.id,addingDays:-2))
        let sameplace=model.nights(park,from:first,count:5).filter { $0.id>=tonight && $0.id<=park.date(night.id,addingDays:2) }
        let nearby=model.places.compactMap { place -> (night:Night,meters:Double,closed:Bool)? in
            let meters=place.distanceMeters(latitude:park.latitude,longitude:park.longitude)
            guard place.id != park.id, meters<=GoingCheck.nearby else { return nil }
            return (model.night(place,on:night.id),meters,model.closure(place) != nil)
        }
        return GoingCheck.alternative(to:night,sameplace:sameplace,nearby:nearby)
    }
    /// The run under way, and what waits for it: one run for each list of nights.
    private static var inFlight:Task<Void,Never>?
    private static var next:[Run]=[]
    private struct Run { let model:PlanModel, now:Date, center:any LocalNotificationCenter, store:GoingNights, defaults:UserDefaults }
    /// One run at a time. A run suspended in a notification call could otherwise add a leave reminder for a
    /// night the user cancelled meanwhile; a call made during a run waits for it, then the run goes once
    /// more from the state as it is by then, with the newest call's arguments for that list of nights.
    static func check(_ model: PlanModel, now: Date = .now, center: any LocalNotificationCenter = SystemNotifications(),
                      store: GoingNights = .shared, defaults: UserDefaults = .standard) async {
        next.removeAll { $0.store===store }
        next.append(Run(model:model,now:now,center:center,store:store,defaults:defaults))
        if let running=inFlight { await running.value; return }
        let task=Task { @MainActor in
            while !next.isEmpty { await perform(next.removeFirst()) }
            inFlight=nil
        }
        inFlight=task
        await task.value
    }
    /// Without permission (Nyx's reminders switch or iOS's) nothing is added, but a leave reminder that no
    /// longer stands is still taken back: iOS keeps pending requests while notifications are off and
    /// delivers them once they are back on, so a night cancelled meanwhile would still say "Time to get ready".
    private static func perform(_ run: Run) async {
        guard DebugScenario.screen == nil else { return }
        let model=run.model, now=run.now, center=run.center, store=run.store
        store.prune(now:now)
        let allowed=run.defaults.bool(forKey:"notificationsEnabled") ? await center.authorized() : false
        var leaving=Set<String>()
        for going in store.nights {
            guard let park=model.park(going.parkID) else { continue }
            let night=model.night(park,on:going.night)
            guard !FieldNight.isOver(night.sky,at:now) else { continue }
            // Said first in both reminders: that the park closes every night, then the closure, else its danger alert.
            let closure=model.closure(park), danger=model.danger(park)
            if allowed, GoingCheck.announces(going,night:night) {
                // Park time, as every time in the reminder, with its zone where this iPhone keeps another clock.
                let body=Sentences.join([GoingCheck.summary(going,night:night,alternative:alternative(model,night:night)),Sentences.end(String(localized:"As of \(park.zonedTime(now))"))])
                let alert=NightReminder(id:"\(prefix)fall-\(going.id)-\(night.score.value)",parkID:park.id,
                                        title:String(localized:"\(park.dayLabel(night.id)) at \(park.shortName) has changed"),
                                        body:ClosureLine.first(body,park:park,closure:closure,danger:danger),fireDate:now.addingTimeInterval(5),timeZone:park.timeZone,night:park.isoDay(night.id))
                if (try? await center.add(alert)) != nil { store.announced(night.score.value,for:going) }
            }
            if let leave=LeaveBy.time(sky:night.sky,driveMinutes:going.driveMinutes), leave.addingTimeInterval(-leaveWarning)>now,
               let line=LeaveBy.line(park:park,sky:night.sky,driveMinutes:going.driveMinutes) {
                let id="\(prefix)leave-\(going.id)"
                // Without permission one already pending stays as it is: the night still stands.
                guard allowed else { leaving.insert(id); continue }
                let body=Sentences.join([line,String(localized:"Last score there: \(night.score.value), \(night.score.band.label).")])
                let reminder=NightReminder(id:id,parkID:park.id,title:String(localized:"Time to get ready for \(park.shortName)"),
                                           body:ClosureLine.first(body,park:park,closure:closure,danger:danger),fireDate:leave.addingTimeInterval(-leaveWarning),timeZone:park.timeZone,night:park.isoDay(night.id))
                if (try? await center.add(reminder)) != nil { leaving.insert(id) }
            }
        }
        // A leave reminder for a night no longer kept, or with its drive time removed, goes.
        let stale=await center.pendingIDs().filter { $0.hasPrefix(prefix+"leave-") && !leaving.contains($0) }
        if !stale.isEmpty { await center.remove(stale) }
    }
}
