import Foundation
import Testing
@testable import Nyx

/// Spanish shipped in the bundle, data-backed names, access notes and the map outline.
struct SpanishAndAccessTests {
    let parks=(try? ParkData.load()) ?? []
    /// A language's compiled table, read directly so the test does not depend on the device language.
    func table(_ language:String) throws -> Bundle {
        let path=try #require(Bundle.main.path(forResource:language,ofType:"lproj"))
        return try #require(Bundle(path:path))
    }
    func spanish(_ key:String) throws -> String { try table("es").localizedString(forKey:key,value:"<missing>",table:nil) }

    // MARK: Spanish

    @Test func spanishIsInTheBundle() throws {
        #expect(Bundle.main.localizations.contains("es"))
        #expect(try spanish("Tonight")=="Esta noche")
        // The Learn essays are catalog strings.
        #expect(try spanish("essay.access").hasPrefix("Un cielo para todos"))
        #expect(try spanish("essay.darkness").hasPrefix("Un cielo que vale la pena proteger"))
    }
    @Test func eclipseSentencesKeepTheMoonCapitalized() throws {
        for type in ["total","partial","penumbral"] {
            let text=try spanish("You were out for the \(type) lunar eclipse at %@.")
            #expect(text.contains("de Luna"),"\(type): \(text)")
        }
    }
    @Test func showerNamesComeFromTheCatalog() throws {
        let showers=SkyEvents.shared.meteorShowers
        #expect(showers.count==13)
        for shower in showers {
            // English devices see the bundled IMO name; Spanish has its own for every code.
            #expect(shower.localizedName==shower.name)
            #expect(try spanish("shower.\(shower.code)") != "<missing>","\(shower.code)")
        }
        #expect(try spanish("shower.GEM")=="Gemínidas")
        #expect(try spanish("shower.LYR")=="Líridas")
    }
    /// Every viewing spot's caveat is a catalog key, so Spanish never shows the bundled English note.
    @Test func viewingSpotNotesAreLocalized() throws {
        let spots=parks.flatMap(\.viewingSpots)
        #expect(spots.count==78)
        for spot in spots { #expect(spot.localizedNote==spot.note,"\(spot.name)") }
        #expect(try spanish("Approximate coordinates. Check current access, opening hours and closures with a ranger. This is not a navigation guide.").hasPrefix("Coordenadas aproximadas"))
        #expect(try spanish("The North Unit keeps Central Time, one hour ahead of the times Nyx shows for this park.").hasPrefix("La Unidad Norte"))
    }

    // MARK: Access

    @Test func roadlessParksSayHowToGetThere() throws {
        let boatOrPlane=["chis","drto","isro","gaar","kova","lacl","katm","glba","npsa","viis","bisc"]
        for id in boatOrPlane {
            let park=try park(id)
            #expect(!park.drivable,"\(id)")
            #expect(park.accessNote?.isEmpty == false,"\(id)")
        }
        for park in parks {
            guard let access=park.access else { #expect(park.drivable); continue }
            #expect(access.sourceURL.hasPrefix("https://www.nps.gov/\(park.nps ?? "")/"),"\(park.id)")
            #expect(access.note.count<=120 && !access.note.contains("!"),"\(park.id)")
            // Keyed by the exact English, so an edited note fails here until every language has it again.
            for language in ["es","de","fr","ja"] {
                let bundle=try table(language)
                let shown=bundle.localizedString(forKey:"access.\(access.note)",value:"<missing>",table:nil)
                #expect(shown != "<missing>" && shown != access.note,"\(park.id) \(language)")
                #expect(access.shown(in:bundle)==shown,"\(park.id) \(language)")
            }
        }
        #expect(parks.filter { $0.access != nil }.count==17)
        #expect(Set(parks.filter { $0.boatOrPlaneNote != nil }.map(\.id))==Set(boatOrPlane))
        // Parks with a note but a road in still count as drivable.
        #expect(try park("dena").drivable && park("dena").access != nil)
        #expect(try park("jotr").drivable && park("jotr").access == nil)
    }
    /// An edited note shows its new English, never the translation of the old one.
    @Test func anEditedAccessNoteNeverKeepsItsOldTranslation() throws {
        let es=try table("es"), chis=try park("chis")
        let note=try #require(chis.access)
        #expect(note.shown(in:es) != note.note)
        let edited=Park.Access(note:note.note+" Boats run on weekends only.",road:false,sourceURL:note.sourceURL)
        #expect(edited.shown(in:es)==edited.note)
    }
    @Test func tripPlannerCanLeaveOutBoatParks() {
        // From Ventura: Channel Islands is in reach as the crow flies, but only by boat.
        let all=TripPlanner.candidates(parks,latitude:34.28,longitude:-119.29,radiusMeters:250*SearchRadius.metersPerMile).map(\.id)
        let drive=TripPlanner.candidates(parks,latitude:34.28,longitude:-119.29,radiusMeters:250*SearchRadius.metersPerMile,drivableOnly:true).map(\.id)
        #expect(all.contains("chis") && !drive.contains("chis"))
        #expect(drive.contains("jotr") && drive==drive.sorted())
        // From Key West, Dry Tortugas is left out and Everglades stays.
        let keys=TripPlanner.candidates(parks,latitude:24.56,longitude:-81.78,radiusMeters:150*SearchRadius.metersPerMile,drivableOnly:true).map(\.id)
        #expect(!keys.contains("drto") && keys.contains("ever"))
    }
    @Test func guideRecordsCarryTheAccessNote() throws {
        let lookup=NightLookup(parks:parks,forecasts:[:],now:Date(timeIntervalSince1970:1_791_000_000))
        let records=lookup.parksNear(park:"Channel Islands",radius:50,system:.miles)
        #expect(records.first { $0.hasPrefix("Channel Islands") }?.contains("getting there:")==true)
    }
}
