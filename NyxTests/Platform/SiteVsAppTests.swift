import Foundation
import Testing
@testable import Nyx

/// get-nyx.com against the app: the numbers the generated pages print (`Scripts/build_site_pages.py`,
/// which ports the app's Moon and Sun) agree with the app's own engine within DECISIONS 2026-12-15
/// "Website Moon": 1 point of the Moon lit, 2 minutes of true darkness. Read from the committed
/// `docs/` pages, so a page built by an older generator, or a port that drifts, fails here.
///
/// Covered: every park page's month table (true darkness on the 15th, shown to 0.1 h, "none" under
/// 15 minutes), every shower row's Moon on every park page, the dates of each new moon in park time,
/// Denali's run of nights without true darkness, American Samoa (south of the equator), and the Milky
/// Way core: the generator's own constants, and the season's months at nine parks.
struct SiteVsAppTests {
    static let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("docs")
    static let year = 2027
    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                         "October", "November", "December"]

    /// Each park page, found by the park's own nps.gov links (the page's most-named park code); where
    /// two parks share a code (Sequoia and Kings Canyon, "seki"), by the page's name.
    static func pages() throws -> [(park: Park, html: String)] {
        let folder = docs.appendingPathComponent("parks")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "html" }
        let code = try Regex(#"nps\.gov/([a-z]{4})/"#)
        var found: [(Park, String)] = []
        for file in files {
            let html = try String(contentsOf: file, encoding: .utf8)
            var counts: [String: Int] = [:]
            for match in html.matches(of: code) { if let id = match.output[1].substring { counts[String(id), default: 0] += 1 } }
            guard let code = counts.max(by: { $0.value < $1.value })?.key else { continue }
            let sharing = TestData.parks.filter { ($0.nps ?? $0.id) == code }
            let named = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: "")
            let letters = { (park: Park) in park.shortName.lowercased().filter { $0.isASCII && $0.isLetter } }
            guard let park = sharing.count == 1 ? sharing.first : sharing.first(where: { letters($0) == named }) else { continue }
            found.append((park, html))
        }
        return found
    }
    static func day(_ park: Park, month: Int, day: Int) throws -> Date {
        try #require(park.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    /// The page set is whole: every bundled park has its page, so nothing below passes by finding none.
    @Test func everyParkHasAPage() throws {
        let pages = try Self.pages()
        let missing = Set(TestData.parks.map(\.id)).subtracting(pages.map(\.park.id))
        #expect(pages.count >= 63, "read \(pages.count) park pages")
        #expect(missing.isEmpty, "parks without a page: \(missing.sorted())")
    }

    /// The month table's true darkness on the 15th, at every park, each month: within the page's
    /// rounding (0.05 h) plus 2 minutes of the app's; "none" only where the app has under 15 minutes.
    @Test func trueDarknessInEveryMonthTable() throws {
        let row = try Regex(#"<th scope="row">([A-Z][a-z]+)</th><td>[^<]*</td><td>[^<]*</td><td>([^<]*)</td>"#)
        let engine = AstronomyEngine()
        var checked = 0, none = 0, worst = 0.0
        for (park, html) in try Self.pages() {
            let table = try #require(html.range(of: "True darkness</th>").map { String(html[$0.upperBound...]) }, "\(park.id): no month table")
            for match in table.matches(of: row).prefix(12) {
                let name = try #require(match.output[1].substring.map(String.init)), cell = try #require(match.output[2].substring.map(String.init))
                let month = try #require(Self.months.firstIndex(of: name)) + 1
                let app = engine.conditions(for: park, on: park.evening(try Self.day(park, month: month, day: 15))).darkHours
                if cell == "none" {
                    #expect(app < 0.25 + 2.0/60, "\(park.id) \(name): the page says none, the app \(app) h")
                    none += 1
                } else {
                    let site = try #require(Double(cell.replacingOccurrences(of: " h", with: "")), "\(park.id) \(name): \(cell)")
                    worst = max(worst, abs(site - app))
                    #expect(abs(site - app) <= 0.05 + 2.0/60, "\(park.id) \(name): page \(site) h, app \(app) h")
                }
                checked += 1
            }
        }
        // Every park's twelve months, with Alaska's summer "none" rows among them.
        #expect(checked >= 63*12 && none >= 8, "checked \(checked), none \(none), worst gap \(worst) h")
    }

    /// Every shower row on every park page: the Moon lit at 10 PM park time on the named night, as the
    /// app counts it (`AstronomyEngine.moonPhase(night:park:)`), within 1 point; "near new moon" is 2% or less.
    @Test func showerRowsCarryTheAppsMoon() throws {
        let item = try Regex(#"\(night of ([A-Z][a-z]+) (\d{1,2}), (?:Moon about (\d{1,3})% lit|near new moon)\)"#)
        let engine = AstronomyEngine()
        var checked = 0, nearNew = 0
        for (park, html) in try Self.pages() {
            for match in html.matches(of: item) {
                let month = try #require(match.output[1].substring.flatMap { Self.months.firstIndex(of: String($0)) }) + 1
                let date = try #require(match.output[2].substring.flatMap { Int($0) })
                let app = engine.moonPhase(night: try Self.day(park, month: month, day: date), park: park).percentLit
                if let lit = match.output[3].substring.flatMap({ Int($0) }) {
                    #expect(abs(lit - app) <= 1, "\(park.id) night of \(month)/\(date): page \(lit)%, app \(app)%")
                } else {
                    #expect(app <= 3, "\(park.id) night of \(month)/\(date): page near new moon, app \(app)%")
                    nearNew += 1
                }
                checked += 1
            }
        }
        #expect(checked >= 63 && nearNew >= 1, "checked \(checked) rows, \(nearNew) near new moon")
    }

    /// Each park page's new moons, in park time: the same park-local day as the app's
    /// (`MoonWeek.newMoon(after:)`), and the same moment to within 3 minutes. Since 2026-12-15 the generator
    /// finds the instant with the app's own Moon (it took Meeus chapter 49 before, up to 7 minutes off, which
    /// moved American Samoa's May 2027 new moon to the day before).
    @Test func newMoonsFallOnTheAppsDays() throws {
        let start = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: .gmt, year: Self.year - 1, month: 12, day: 20)))
        var app: [Date] = [], from = start
        while app.count < 15 { let next = MoonWeek.newMoon(after: from); app.append(next); from = next.addingTimeInterval(86_400) }
        let line = try Regex(#"<li>([A-Z][a-z]+day, [A-Z][a-z]+ \d{1,2} at \d{1,2}:\d{2} [AP]M)</li>"#)
        var checked = 0
        for (park, html) in try Self.pages() where ["jotr", "dena", "npsa", "acad", "hale"].contains(park.id) {
            let section = try #require(html.range(of: "New moons in \(Self.year), in park time").map { String(html[$0.upperBound...].prefix(2_000)) }, "\(park.id)")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = park.timeZone
            formatter.amSymbol = "AM"; formatter.pmSymbol = "PM"
            formatter.dateFormat = "EEEE, MMMM d 'at' h:mm a yyyy"
            let listed = section.matches(of: line).compactMap { $0.output[1].substring.flatMap { formatter.date(from: "\($0) \(Self.year)") } }
            #expect(listed.count >= 12, "\(park.id): read \(listed.count) new moons")
            for site in listed {
                let nearest = try #require(app.min { abs($0.timeIntervalSince(site)) < abs($1.timeIntervalSince(site)) })
                let gap = abs(nearest.timeIntervalSince(site))
                // The app halves to 30 s, the site to under 1 s.
                #expect(park.calendar.isDate(nearest, inSameDayAs: site), "\(park.id): page \(site), app \(nearest)")
                #expect(gap <= 120 + 60, "\(park.id): page \(site), app \(nearest), \(Int(gap)) s apart")
                checked += 1
            }
        }
        #expect(checked >= 5*12)
    }

    /// Denali's FAQ names the run of nights without true darkness ("From about April 12 to August 29"):
    /// inside it the app has none; two days outside it the app has some.
    @Test func denalisNightsWithoutTrueDarkness() throws {
        let (park, html) = try #require(try Self.pages().first { $0.park.id == "dena" })
        let phrase = try Regex(#"From about ([A-Z][a-z]+) (\d{1,2}) to ([A-Z][a-z]+) (\d{1,2}), there is no true darkness"#)
        let match = try #require(html.firstMatch(of: phrase))
        func date(_ month: Substring?, _ day: Substring?) throws -> Date {
            try Self.day(park, month: try #require(month.flatMap { Self.months.firstIndex(of: String($0)) }) + 1, day: try #require(day.flatMap { Int($0) }))
        }
        let first = try date(match.output[1].substring, match.output[2].substring)
        let last = try date(match.output[3].substring, match.output[4].substring)
        let engine = AstronomyEngine()
        func dark(_ day: Date) -> Double { engine.conditions(for: park, on: park.evening(day)).darkHours }
        func shift(_ day: Date, _ days: Int) throws -> Date { try #require(park.calendar.date(byAdding: .day, value: days, to: day)) }
        var day = try shift(first, 1), nights = 0
        let insideEnd = try shift(last, -1)
        while day <= insideEnd { #expect(dark(day) == 0, "\(day)"); day = try shift(day, 1); nights += 1 }
        #expect(nights > 100, "checked \(nights) nights")
        #expect(dark(try shift(first, -2)) > 0)
        #expect(dark(try shift(last, 2)) > 0)
    }

    // MARK: The Milky Way core

    /// The generator stays on this Mac (it is never committed), so a checkout without it skips the constants' test, visibly.
    static let generator = docs.deletingLastPathComponent().appendingPathComponent("Scripts/build_site_pages.py")

    /// The generator places the core where the app does and counts it up from the same height: a page's
    /// months (below) rest on both. An older build gave 18 park pages other months than today's.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: SiteVsAppTests.generator.path), "Scripts/build_site_pages.py is not in this checkout"))
    func theGeneratorsCoreIsTheApps() throws {
        let source = try String(contentsOf: Self.generator, encoding: .utf8)
        func numbers(_ pattern: String) throws -> [Double] {
            let match = try #require(source.firstMatch(of: try Regex(pattern).anchorsMatchLineEndings()), "not found: \(pattern)")
            return match.output.dropFirst().compactMap { $0.substring.flatMap { Double($0) } }
        }
        let point = try numbers(#"^CORE_RA, CORE_DEC = (-?[0-9.]+), (-?[0-9.]+)"#), height = try numbers(#"^CORE_MIN_ALT = (-?[0-9.]+)"#)
        try #require(point.count == 2 && height.count == 1)
        #expect(abs(point[0] - SkyAlmanac.coreRA*180/Double.pi) < 1e-6 && abs(point[1] - SkyAlmanac.coreDec*180/Double.pi) < 1e-6, "generator \(point)")
        #expect(height[0] == SkyAlmanac.coreMinimumAltitude)
    }
    /// The months each page gives the core are the app's season (`CoreSeason`): Zion from February, Acadia from March,
    /// Olympic from April and American Samoa from January, each of which the pages once began a month late; and at Denali,
    /// where the page says it is too low, the app finds no season. The page counts a month with any night of an hour or more,
    /// so an edge the app puts within a day of a month's end may be told as either month (Acadia's last night is about September 1).
    @Test func theCoreSeasonsMonthsAreTheApps() throws {
        let said = try Regex(#"<dt>Milky Way core</dt><dd>(?:Up in true darkness|Above the horizon after dark) from ([A-Z][a-z]+) to ([A-Z][a-z]+)"#)
        let ids: Set = ["zion", "acad", "olym", "npsa", "jotr", "deva", "hale", "mora", "dena"]
        var checked: Set<String> = []
        for (park, html) in try Self.pages() where ids.contains(park.id) {
            let season = CoreSeason.find(park: park, from: try Self.day(park, month: 1, day: 1), days: 365)
            checked.insert(park.id)
            guard let match = html.firstMatch(of: said) else {
                #expect(html.contains("<dt>Milky Way core</dt><dd>Too low here"), "\(park.id): no core line read")
                #expect(season == nil, "\(park.id): the page has no season, the app \(String(describing: season))")
                continue
            }
            let app = try #require(season, "\(park.id): the page has a season, the app none")
            func months(near edge: Date) -> Set<Int> {
                Set((-1...1).map { park.calendar.component(.month, from: park.date(edge, addingDays: $0)) })
            }
            let first = try #require(match.output[1].substring.flatMap { Self.months.firstIndex(of: String($0)) }) + 1
            let last = try #require(match.output[2].substring.flatMap { Self.months.firstIndex(of: String($0)) }) + 1
            #expect(months(near: app.start).contains(first), "\(park.id): the page begins in month \(first), the app on \(park.isoDay(app.start))")
            #expect(months(near: app.end).contains(last), "\(park.id): the page ends in month \(last), the app on \(park.isoDay(app.end))")
        }
        #expect(checked == ids)
    }
}
