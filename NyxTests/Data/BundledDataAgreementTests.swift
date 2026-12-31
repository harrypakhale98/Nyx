import Foundation
import Testing
@testable import Nyx

/// The bundled files agree with one another: every park a file names is a park, a town is spelled the same
/// in the sky-glow file as in the place list, and each file says where it came from (SPEC 4.5). Read from
/// `Nyx/Resources`, so a rebuilt file is checked before any screen reads it.
struct BundledDataAgreementTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Nyx/Resources")
    static func json(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent(name)))
    }
    static func object(_ name: String) throws -> [String: Any] { try #require(try json(name) as? [String: Any], "\(name) is not an object") }

    // MARK: Parks

    /// Every park id in every park-keyed file is one of parks.json's, and the files that cover all 63 do:
    /// a mistyped or dropped id would leave that park without its clouds, horizon or sky glow, silently.
    @Test func everyParkAFileNamesIsAPark() throws {
        let parks = Set(TestData.parks.map(\.id))
        try #require(parks.count == 63)
        // Each file, the key its parks are under, and whether it covers every park.
        let files: [(name: String, key: String, whole: Bool)] = [
            ("cloud-climate.json", "parks", true), ("horizons.json", "places", true), ("nps-visits.json", "parks", true), ("skyglow.json", "parks", true),
            ("night-access.json", "parks", false), ("night-climate.json", "parks", false), ("nps-skies.json", "parks", false)]
        for file in files {
            let ids = Set(try #require(try Self.object(file.name)[file.key] as? [String: Any], "\(file.name): no \(file.key)").keys)
            #expect(!ids.isEmpty && ids.subtracting(parks).isEmpty, "\(file.name) names \(ids.subtracting(parks).sorted())")
            if file.whole { #expect(parks.subtracting(ids).isEmpty, "\(file.name) lacks \(parks.subtracting(ids).sorted())") }
        }
        let spots = try #require(try Self.object("accessible-spots.json")["spots"] as? [[String: Any]])
        let named = spots.compactMap { $0["park"] as? String }
        #expect(!spots.isEmpty && named.count == spots.count && Set(named).subtracting(parks).isEmpty, "accessible-spots.json names \(Set(named).subtracting(parks).sorted())")
        // A park the climate leaves out is withheld with its reason, never simply missing.
        let climate = try Self.object("night-climate.json")
        let kept = Set(try #require(climate["parks"] as? [String: Any]).keys)
        let withheld = Set(try #require(climate["withheld"] as? [[String: Any]]).compactMap { $0["id"] as? String })
        #expect(kept.isDisjoint(with: withheld) && kept.union(withheld) == parks)
    }

    /// The app's credit names every park whose temperatures the file's `source` says were read from NSF NCAR's
    /// copy of ERA5, and no other (CC BY 4.0), in every language of both catalogs.
    @Test func theCreditNamesTheParksReadFromNCAR() throws {
        let source = try #require(try Self.object("night-climate.json")["source"] as? String)
        let read = TestData.parks.filter { source.contains($0.name) }
        try #require(!read.isEmpty)
        let root = Self.resources.deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Nyx/Resources/Localizable.xcstrings", "NyxVision/Resources/Localizable.xcstrings"] {
            let catalog = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(path))) as? [String: Any])
            let strings = try #require(catalog["strings"] as? [String: [String: Any]])
            let keys = strings.keys.filter { $0.hasPrefix("Usual night temperatures:") && $0.contains("NSF NCAR") }
            try #require(keys.count == 1, "\(path): \(keys)")
            let languages = try #require(strings[keys[0]]?["localizations"] as? [String: [String: [String: String]]])
            #expect(languages.count == 5, "\(path): \(languages.keys.sorted())")
            for (language, unit) in languages {
                let line = try #require(unit["stringUnit"]?["value"])
                for park in TestData.parks {
                    #expect(line.contains(park.shortName) == source.contains(park.name), "\(path), \(language): \(park.shortName)")
                }
            }
        }
    }

    // MARK: Towns

    /// Letters alone: "Ciudad Juárez" and "ciudad juarez" are one town.
    static func folded(_ name: String) -> String { name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) }

    /// A town whose glow the sky-glow file names is spelled as the place list spells it, accents included: the park's
    /// page and the starting-point search show both. The same town is one within 350 km of the park whose name has the same
    /// letters, or ends with them ("Acuna" for "Ciudad Acuña"). Towns the list does not have are left alone.
    @Test func skyGlowTownsAreSpelledAsPlaces() throws {
        let file = try Self.object("places.json")
        let rows = (file["places"] as? [[Any]] ?? []) + (file["nearbyOnly"] as? [[Any]] ?? [])
        let towns = rows.compactMap { row -> (name: String, latitude: Double, longitude: Double)? in
            guard row.count > 3, let name = row[0] as? String, let latitude = row[2] as? Double, let longitude = row[3] as? Double else { return nil }
            return (name, latitude, longitude)
        }
        try #require(towns.count == rows.count && towns.count > 30_000)
        let glow = try #require(try Self.object("skyglow.json")["parks"] as? [String: [String: Any]])
        var same = 0, wrong: Set<String> = []
        for park in TestData.parks {
            let entry = try #require(glow[park.id], "\(park.id)")
            let spots = entry["spots"] as? [[String: Any]] ?? []
            let domes = ([entry] + spots).flatMap { $0["domes"] as? [[String: Any]] ?? [] }
            let cities = Set(domes.compactMap { $0["city"] as? String })
            let near = Set(towns.filter { park.distanceMeters(latitude: $0.latitude, longitude: $0.longitude) <= 350_000 }.map(\.name))
            for city in cities {
                if near.contains(city) { same += 1; continue }
                let letters = Self.folded(city)
                for town in near where Self.folded(town) == letters || Self.folded(town).hasSuffix(" " + letters) {
                    wrong.insert("\(park.id): \(city), places.json has \(town)")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.sorted().joined(separator: "; "))")
        #expect(same > 50, "\(same) towns matched")
    }

    // MARK: Provenance

    static let fields = ["source", "license", "credit", "built"]
    /// The bare lists, which have nowhere to carry the fields (SPEC 4.5).
    static let lists: Set = ["parks.json", "catalog.json", "stars.json"]
    /// Files from before the rule and what each still lacks (SPEC 4.5: "several older files carry only some of them").
    /// Rebuilt, a file carries all four and leaves this list; none is added to it.
    static let older: [String: Set<String>] = [
        "constellations.json": ["license", "credit", "built"], "deep-sky.json": ["license", "credit", "built"],
        "moon-features.json": ["license", "credit", "built"], "star-names.json": ["license", "credit", "built"],
        "us-outline.json": ["license", "credit", "built"],
        "names-de.json": ["credit", "built"], "names-es.json": ["credit", "built"], "names-fr.json": ["credit", "built"], "names-ja.json": ["credit", "built"],
        "places.json": ["built"], "world-land.json": ["built"]]
    /// `built` names the scripts but no date. The cloud climate's was never recorded (`Research/notes/cloud-climate-world.md`);
    /// the sky events' line gives none either.
    static let undated: Set = ["cloud-climate.json", "sky-events.json"]

    /// Every bundled data file says its source, licence, credit and how it was built, but for the older files above.
    @Test func everyDataFileSaysWhereItCameFrom() throws {
        let names = try FileManager.default.contentsOfDirectory(at: Self.resources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map(\.lastPathComponent)
        #expect(names.count >= 23 && Self.lists.union(Self.older.keys).union(Self.undated).isSubset(of: names))
        for name in names where !Self.lists.contains(name) {
            let file = try Self.object(name)
            let missing = Set(Self.fields.filter { (file[$0] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            #expect(missing == Self.older[name] ?? [], "\(name) lacks \(missing.sorted())")
            guard !missing.contains("built"), !Self.undated.contains(name) else { continue }
            #expect((file["built"] as? String ?? "").contains(#/20\d\d-\d\d-\d\d/#), "\(name): built gives no date")
        }
    }
}
