import Foundation

/// The usual temperatures of a month's nights, for planning past the forecast: from ERA5 (Copernicus
/// Climate Change Service, CC BY 4.0), monthly averages by hour of day over 2015–2024. For the curated
/// parks (`night-climate.json`) at the main viewing spot's own elevation; elsewhere from the bundled
/// world grid (`SkyGrid.nightTemperatures`), at the grid cell's model terrain where a place's
/// elevation is unknown. "Before dawn" is the coldest of the two hours before sunrise: a usual value,
/// about 1–3 °C warmer than the average nightly low, so it is never called the low. Checked against
/// NOAA's 1991–2020 normals at 39 stations, 31 of them near parks: moved to the station's height, and
/// with that gap to the nightly low taken out, the typical error is 2.1 °C (bias +0.4 °C, the worst
/// single month 7.2 °C). A valley floor can run 2–4 °C colder on clear winter nights than said. See
/// `Research/notes/night-climate.md`.
nonisolated struct NightClimate: Sendable {
    nonisolated struct Months: Codable, Sendable, Equatable {
        let dawn: [Double]
        let evening: [Double]
        let dewSpread: [Double]
    }
    nonisolated struct Usual: Sendable, Equatable {
        let dawn: Double
        let evening: Double
        let dewSpread: Double
    }
    let parks: [String: Months]
    /// Parks whose usual temperatures are known to be wrong at the main viewing spot (`withheld` in
    /// night-climate.json, with the reason): no figure is shown for them, and the world grid, the same
    /// record read more coarsely, never stands in.
    var withheld: Set<String> = []
    /// Where those parks' forecasts are asked for: no other place within `withheldReach` gets a figure.
    var withheldPoints: [Point] = []
    nonisolated struct Point: Sendable, Equatable {
        let latitude: Double
        let longitude: Double
    }
    /// How far (meters, straight-line) a withheld park speaks for the world grid around it: a saved spot
    /// there would otherwise show the same disproved record. Of the 18 NOAA stations within 100 km of the
    /// two parks' points, the grid as shown has a dawn more than 4 °C warmer than the whole day's mean at 5
    /// (McCarthy 21 km and Silver Lake 85 km from Wrangell-St. Elias; three on the Kenai Peninsula, 74 to
    /// 98 km from Exit Glacier), which no usual dawn can be. At Exit Glacier itself it comes within 1.3 °C
    /// of the station, but only because its cell stands 600 m higher: at the station's height it is up to
    /// 5.3 °C too warm. Anchorage (115 km) and Nabesna (111 km) pass, and keep their figures. Elsewhere in
    /// Alaska the grid still fails at 17 of 171 stations, most of them in the interior's winter.
    static let withheldReach = 100_000.0
    static let shared: NightClimate = load() ?? NightClimate(parks: [:])
    static func load(bundle: Bundle = .main) -> NightClimate? {
        guard let url = bundle.url(forResource: "night-climate", withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }
    static func decode(_ data: Data, places: [Park] = (try? ParkData.load()) ?? []) -> NightClimate? {
        struct File: Decodable { let parks: [String: Months]; let withheld: [Withheld]? }
        return (try? JSONDecoder().decode(File.self, from: data)).map { file in
            let withheld = Set(file.withheld?.map(\.id) ?? [])
            return NightClimate(parks: file.parks.filter { $0.value.dawn.count == 12 && $0.value.evening.count == 12 && $0.value.dewSpread.count == 12 },
                                withheld: withheld,
                                withheldPoints: places.filter { withheld.contains($0.id) }.map(\.forecastPoint).map { Point(latitude: $0.latitude, longitude: $0.longitude) })
        }
    }
    /// A withheld park, as the file lists it (with the reason, for whoever reads the file).
    private nonisolated struct Withheld: Decodable { let id: String }
    /// A place's usual night in a month (1–12): a curated park's own figures, else the world grid's;
    /// nil where neither has one, for a park whose figures are withheld, and for any place without figures
    /// of its own within `withheldReach` of one.
    func usual(_ park: Park, month: Int, grid: SkyGrid? = .shared) -> Usual? {
        guard (1...12).contains(month), !withheld.contains(park.id) else { return nil }
        if let months = parks[park.id] { return Usual(dawn: months.dawn[month-1], evening: months.evening[month-1], dewSpread: months.dewSpread[month-1]) }
        guard let grid, !withheldPoints.contains(where: { Park.distance($0.latitude, $0.longitude, park.latitude, park.longitude) <= Self.withheldReach }) else { return nil }
        return grid.nightTemperatures(latitude: park.latitude, longitude: park.longitude, month: month).map { Usual(dawn: $0.dawn, evening: $0.evening, dewSpread: $0.dewSpread) }
    }
    /// A difference between two temperatures ("2 °C", "4 °F") in the reader's units. A difference only scales:
    /// the system's own conversion of a temperature adds 32 as well, and would call 2 °C colder 36 °F colder.
    static func difference(_ celsius: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let unit = UnitTemperature(forLocale: locale, usage: .weather)
        let value = unit == .fahrenheit ? celsius*1.8 : celsius
        return Measurement(value: value, unit: unit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }
    /// Within this many degrees of its dew point before dawn, the air usually leaves dew on glass.
    static let dewSpread = 2.0
    /// "Usually about 12 °C two hours after dark and 4 °C before dawn in October." in the reader's
    /// units, and whether dew is usual; nil without figures. The same words on iPhone and Vision Pro.
    func lines(_ park: Park, month: Int, grid: SkyGrid? = .shared) -> (temperatures: String, dew: String?)? {
        guard let usual = usual(park, month: month, grid: grid) else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.locale = .current
        let name = calendar.standaloneMonthSymbols[month-1]
        func degrees(_ celsius: Double) -> String {
            Measurement(value: celsius, unit: UnitTemperature.celsius)
                .formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
        }
        // The usual night mixes cloudy nights with clear ones; a clear night, the kind worth going out on,
        // loses more heat, and valleys pool cold air the 31 km record cannot see. Said every time.
        let temperatures = Sentences.join([String(localized: "Usually about \(degrees(usual.evening)) two hours after dark and \(degrees(usual.dawn)) before dawn in \(name)."),
                                           String(localized: "Clear nights, the ones worth going out on, are often several degrees colder.")])
        let dew = usual.dewSpread <= Self.dewSpread ? String(localized: "The air is usually near its dew point before dawn this month: expect dew on lenses.") : nil
        return (temperatures, dew)
    }
}
