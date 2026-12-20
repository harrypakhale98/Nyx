import Foundation
import CoreTransferable
import UniformTypeIdentifiers

// MARK: Dark weekends

/// The long view for one place: around each of the next six new moons, the weekend (the two nights
/// before the region's days off: Friday and Saturday where the weekend is Saturday and Sunday,
/// Thursday and Friday where it is Friday and Saturday) whose better night scores highest. Far ahead
/// a score rests on the place's usual clouds for the month and says so (`Night.basisLabel`); the
/// Moon and the hours of true darkness are exact. For deciding which weekends to ask off and book, months ahead.
nonisolated enum DarkWeekends {
    struct Weekend: Sendable, Identifiable {
        var id: Date { firstNight.id }
        let newMoon: Date
        let firstNight: Night
        let secondNight: Night
        /// The weekend's better night, the one the row leads with.
        var best: Night { NightPlanner.better(secondNight,firstNight) ? secondNight : firstNight }
    }
    static let lunations=6
    /// A weekend counts for a new moon when its first night falls within this many days either side.
    static let reach=4
    /// The next `count` new moons from `now`.
    static func newMoons(after now: Date, count: Int=lunations) -> [Date] {
        var moons: [Date]=[], from=now
        for _ in 0..<count { let next=MoonWeek.newMoon(after:from); moons.append(next); from=next.addingTimeInterval(86400) }
        return moons
    }
    /// The weekends' first nights (as the park's evenings) within `reach` days of a new moon: the night
    /// before the first day off, by the device calendar's weekend (`TripDay`). Where the weekend is one
    /// day (Sunday alone), the night before that one leads, so the pair still holds the free night.
    static func firstNights(around newMoon: Date, park: Park, calendar: Calendar = .current) -> [Date] {
        let evening=park.evening(newMoon)
        func beforeDayOff(_ evening: Date) -> Bool {
            let day=park.calendar.dateComponents([.year,.month,.day],from:evening)
            return TripDay(year:day.year ?? 2000,month:day.month ?? 1,day:day.day ?? 1).isNightBeforeDayOff(calendar:calendar)
        }
        return (-reach...reach).map { park.date(evening,addingDays:$0) }.filter { beforeDayOff($0) && !beforeDayOff(park.date($0,addingDays:-1)) }
            .map { beforeDayOff(park.date($0,addingDays:1)) ? $0 : park.date($0,addingDays:-1) }
    }
    /// The best weekend around each new moon still ahead. `night` scores a park's evening as every
    /// screen does; `closure` counts against a night as wherever a best night is chosen.
    static func plan(park: Park, newMoons: [Date], tonight: Date, closure: String?, calendar: Calendar = .current, night: (Date) -> Night) -> [Weekend] {
        let closures=closure.map { [park.id:$0] } ?? [:]
        return newMoons.compactMap { moon in
            let weekends=firstNights(around:moon,park:park,calendar:calendar).filter { $0>=tonight }.map { first in
                Weekend(newMoon:moon,firstNight:night(first),secondNight:night(park.date(first,addingDays:1)))
            }
            return weekends.min { NightPlanner.better($0.best,$1.best,closures:closures) }
        }
    }
    /// "New moon Mar 11" in the place's calendar.
    static func newMoonLine(_ weekend: Weekend) -> String {
        let format=weekend.firstNight.park.nightStyle().month(.abbreviated).day()
        return String(localized:"New moon \(weekend.newMoon.formatted(format))")
    }
    /// What the page says above the rows about what far-off scores rest on, from every row whose
    /// better night has no forecast (a row the forecast reaches says its own basis): the usual clouds
    /// when each counts clouds, the Moon and darkness only when none does, both otherwise. Haleakalā
    /// has usual clouds it cannot use past its summit forecast (`NightPlanner.night`), so it is never
    /// said to have none.
    static func header(_ weekends: [Weekend]) -> String {
        let far=weekends.filter { $0.best.basis == .usual }
        let counted=far.filter { $0.best.score.cloudPoints != nil }.count
        if counted == far.count {
            return String(localized:"Around each new moon, the weekend with the darkest night. Far ahead, scores rest on the usual clouds; the Moon and the hours of true darkness are exact.")
        }
        if counted>0 {
            return String(localized:"Around each new moon, the weekend with the darkest night. Far ahead, scores rest on the usual clouds, or on the Moon and darkness only where those cannot be used; the Moon and the hours of true darkness are exact.")
        }
        return far.contains { $0.best.park.aboveInversion == true }
            ? String(localized:"Around each new moon, the weekend with the darkest night. Far ahead, the usual clouds cannot be used here, so scores rest on the Moon and the hours of true darkness, which are exact.")
            : String(localized:"Around each new moon, the weekend with the darkest night. Far ahead, this place has no usual clouds to go on, so scores rest on the Moon and the hours of true darkness, which are exact.")
    }
    /// The basis a row shows beside its new moon: none for usual clouds, which the header says once;
    /// "Moon and darkness only" for a night that counts no clouds; a forecast's own words otherwise.
    /// A better night with no true darkness (Alaska near midsummer) says that first, as its score is
    /// capped below 40 for it (`noDarkness`).
    static func rowLabels(_ weekend: Weekend) -> [String] {
        let best=weekend.best
        return noDarkness(weekend)+(best.basis == .usual && best.score.cloudPoints != nil ? [] : best.standaloneBasisLabels)
    }
    /// "No true darkness" when the row's better night has none; empty otherwise.
    static func noDarkness(_ weekend: Weekend) -> [String] {
        weekend.best.sky.darkHours>0 ? [] : [String(localized:"No true darkness")]
    }
    /// What VoiceOver hears for a row.
    static func spoken(_ weekend: Weekend) -> String {
        let park=weekend.firstNight.park
        return Sentences.join([String(localized:"\(park.dayLabel(weekend.firstNight.id)) and \(park.dayLabel(weekend.secondNight.id)): \(weekend.firstNight.score.value) and \(weekend.secondNight.score.value)."),
                               Sentences.end(newMoonLine(weekend))]+(noDarkness(weekend)+weekend.best.standaloneBasisLabels).map(Sentences.end))
    }
}

// MARK: Milky Way season

/// When the Milky Way's bright core is up at least an hour in true darkness, by geometry alone (the
/// Moon is left out: its nights are the weekends'). Found by stepping through the coming year,
/// three days at a time, then day by day at the edges. Nil where the core never climbs high enough.
nonisolated struct CoreSeason: Sendable, Equatable {
    let start: Date
    let end: Date
    /// True when today is inside the season.
    let now: Bool
    static let minimum: TimeInterval=3600
    static func find(park: Park, from today: Date, days: Int=366, engine: AstronomyEngine=AstronomyEngine(), almanac: SkyAlmanac=SkyAlmanac()) -> CoreSeason? {
        let first=park.evening(today)
        func up(_ offset: Int) -> Bool {
            let sky=engine.conditions(for:park,on:park.date(first,addingDays:offset))
            guard sky.darkHours>0 else { return false }
            return (almanac.core(for:park,sky:sky).dark?.duration ?? 0)>=minimum
        }
        // Coarse pass, then the exact days either side of each change.
        let marks=Array(stride(from:0,to:days,by:3)).map { ($0,up($0)) }
        guard let on=marks.firstIndex(where:\.1) else { return nil }
        func edge(after a: Int, before b: Int, wanted: Bool) -> Int { (a+1...b).first { up($0)==wanted } ?? b }
        let startDay=on==0 ? 0 : edge(after:marks[on-1].0,before:marks[on].0,wanted:true)
        let off=marks[on...].firstIndex { !$0.1 }
        let endDay=off.map { edge(after:marks[$0-1].0,before:marks[$0].0,wanted:false)-1 } ?? (days-1)
        return CoreSeason(start:park.date(first,addingDays:startDay),end:park.date(first,addingDays:endDay),now:startDay==0)
    }
    /// "Milky Way season at Joshua Tree runs until about Oct 12." or "…opens about Feb 20 and runs to about Oct 12."
    func sentence(_ park: Park) -> String {
        let format=park.nightStyle().month(.abbreviated).day()
        let from=start.formatted(format), to=end.formatted(format)
        return now ? String(localized:"Milky Way season at \(park.shortName) runs until about \(to): the core is up at least an hour in true darkness on moonless nights.")
                   : String(localized:"Milky Way season at \(park.shortName) opens about \(from) and runs to about \(to): the core is up at least an hour in true darkness on moonless nights.")
    }
}

// MARK: Into a calendar

/// The weekends' nights as one calendar file (iCalendar, `.ics`) the person shares to their
/// calendar app: one event per night, from true darkness to its end, with the score and what it
/// rests on. Built on this device; nothing is sent, and no calendar is read.
nonisolated struct DarkNightsCalendar: Transferable {
    let park: Park
    let nights: [Night]
    var closure: String?=nil
    /// The park's danger alert, where no closure stands.
    var danger: String?=nil
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType:.calendarEvent) { file in
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(file.fileName)
            try Data(file.text().utf8).write(to:url,options:.atomic)
            return SentTransferredFile(url)
        }
    }
    var fileName: String { "Nyx \(park.shortName).ics".replacingOccurrences(of:"/",with:"-") }
    /// "20270313T034500Z": a moment in UTC, as the file's times are written.
    static func stamp(_ date: Date) -> String {
        var calendar=Calendar(identifier:.gregorian); calendar.timeZone = .gmt
        let c=calendar.dateComponents([.year,.month,.day,.hour,.minute,.second],from:date)
        return String(format:"%04d%02d%02dT%02d%02d%02dZ",c.year ?? 0,c.month ?? 0,c.day ?? 0,c.hour ?? 0,c.minute ?? 0,c.second ?? 0)
    }
    /// Text escaped as iCalendar asks: backslash, semicolon, comma and line breaks.
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:";",with:"\\;").replacingOccurrences(of:",",with:"\\,").replacingOccurrences(of:"\n",with:"\\n")
    }
    /// Lines longer than 75 bytes folded onto continuation lines, as the format asks.
    static func fold(_ line: String) -> String {
        var out: [String]=[], current=""
        for character in line {
            if (current+String(character)).utf8.count>(out.isEmpty ? 75 : 74) { out.append(current); current="" }
            current.append(character)
        }
        out.append(current)
        return out.joined(separator:"\r\n ")
    }
    /// Each night as the single "Add to Calendar" event reads (`CalendarDraft`): its title, hours and notes.
    func text(now: Date = .now) -> String {
        var lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//Nyx//Dark nights//EN","CALSCALE:GREGORIAN"]
        for night in nights {
            let draft=CalendarDraft(night:night,closure:closure,danger:danger)
            lines+=["BEGIN:VEVENT","UID:nyx-\(park.id)-\(park.isoDay(night.id))","DTSTAMP:\(Self.stamp(now))","DTSTART:\(Self.stamp(draft.start))","DTEND:\(Self.stamp(draft.end))",
                    "SUMMARY:"+Self.escape(draft.title),"LOCATION:"+Self.escape(draft.location),"DESCRIPTION:"+Self.escape(draft.notes)]
            if let url=draft.url { lines.append("URL:"+url.absoluteString) }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(Self.fold).joined(separator:"\r\n")+"\r\n"
    }
}
