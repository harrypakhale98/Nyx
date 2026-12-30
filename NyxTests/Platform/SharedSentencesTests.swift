import Foundation
import Testing
@testable import Nyx

/// Fixed sentences said on more than one device come from one builder ("Fixed sentences shared",
/// 2026-12-15): the Bortle line, the class value and its note, and the "Ask a ranger" empty state
/// live in `Park.swift`, which the iPhone, the watch and Vision Pro all compile, and every surface
/// that shows them reads them there. Vision Pro's park list explains its "Estimate" rows with the
/// iPhone's own note (`UsualCloudsNote.estimate`).
struct SharedSentencesTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static func source(_ path: String) throws -> String { try String(contentsOf: root.appending(path: path), encoding: .utf8) }
    /// Every Swift file a shipping target compiles from its own folder.
    private static func shippingSources() throws -> [(path: String, text: String)] {
        let folders = ["Nyx", "NyxWidgets", "NyxWatch", "NyxWatchShared", "NyxWatchWidgets", "NyxVision", "NyxVisionWidgets"]
        var found: [(String, String)] = []
        for folder in folders {
            guard let walker = FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where url.pathExtension == "swift" {
                found.append((url.path.replacingOccurrences(of: root.path+"/", with: ""), try String(contentsOf: url, encoding: .utf8)))
            }
        }
        return found
    }

    /// The words themselves, as each surface shows them (the String Catalog keys they always had).
    @Test func theSharedSentencesSayWhatEverySurfaceSaid() throws {
        let jotr = try park("jotr")
        #expect(jotr.bortleLine == "Bortle class \(jotr.bortleEstimate) of 9 (1 is the darkest), estimated.")
        #expect(jotr.bortleValue == "Class \(jotr.bortleEstimate) of 9")
        #expect(Park.bortleNote == "Artificial light in the sky, as a conservative Bortle estimate. It is not a measurement.")
    }

    /// What a park with no viewing spot says: the two that close every night point to a ranger and
    /// evening programs (the closing itself is said beside the score), Biscayne points to its islands, and every other park keeps the general sentence. It goes by the park alone, so it holds
    /// whatever spots the bundled data lists.
    @Test func aParkWithNoViewingSpotSaysWhatIsTrueThere() throws {
        for id in ["pefo", "whsa"] {
            #expect(try park(id).noViewingSpot == "No viewing spot listed. Ask a ranger about evening programs.")
        }
        #expect(try park("bisc").noViewingSpot == "Nyx has no viewing spot on Biscayne's islands yet. Ask a ranger where you can camp with an open horizon.")
        for other in try ParkData.load() where !["pefo", "whsa", "bisc"].contains(other.id) {
            #expect(other.noViewingSpot == "Ask a ranger for a permitted viewing area with an open horizon. Nyx has no verified viewing spot for this park yet.", "\(other.id)")
        }
        // Petrified Forest's closing note is the park's, in every month: the After dark panel reads the
        // park's rules, so it shows whether or not the rule names a spot.
        #expect(NightAccess.shared.rules("pefo").contains { rule in rule.kind == "nightClosure" && (1...12).allSatisfy { rule.applies(inMonth: $0) } })
    }

    /// Each surface reads the shared builder: the iPhone's breakdown, sky glow page and viewing spots,
    /// the watch's night, and Vision Pro's night.
    @Test func everySurfaceReadsTheSharedBuilder() throws {
        let uses: [String: [String]] = [
            "Nyx/Views/Park/ScoreBreakdownView.swift": ["night.park.bortleLine", "Park.bortleNote"],
            "Nyx/Views/Park/SkyGlowViews.swift": ["park.bortleValue", "park.noViewingSpot"],
            "Nyx/Views/Plan/NightActions.swift": ["park.noViewingSpot"],
            "NyxWatch/WatchViews.swift": ["night.park.bortleLine"],
            "NyxVision/Window/NightDetail.swift": ["park.bortleValue", "Park.bortleNote", "park.noViewingSpot"],
        ]
        for (path, builders) in uses {
            let text = try Self.source(path)
            for builder in builders { #expect(text.contains(builder), "\(path) should read \(builder)") }
        }
    }

    /// No copy left: outside `Park.swift`, no shipping file writes these sentences out again.
    @Test func noSurfaceKeepsItsOwnCopy() throws {
        let copies = ["of 9 (1 is the darkest), estimated.", "as a conservative Bortle estimate. It is not a measurement.",
                      "Ask a ranger for a permitted viewing area with an open horizon.", "so Nyx lists no viewing spot here.",
                      "Nyx has no viewing spot on Biscayne's islands yet."]
        for file in try Self.shippingSources() where file.path != "Nyx/Models/Park.swift" {
            for copy in copies { #expect(!file.text.contains(copy), "\(file.path) writes out its own copy of \"\(copy)\"") }
        }
    }

    /// Vision Pro's park list explains its "Estimate" rows in the iPhone's words: the note is compiled
    /// for visionOS (its guard names both systems) and the list's header reads it.
    @Test func visionExplainsEstimateRowsAsTheIPhone() throws {
        let climate = try Self.source("Nyx/Models/CloudClimate.swift")
        // The last compiler guard before the note's declaration is the one that names Vision Pro.
        let before = try #require(climate.components(separatedBy: "nonisolated struct UsualCloudsNote").first)
        let lastGuard = before.components(separatedBy: "\n").last { $0.hasPrefix("#if") || $0.hasPrefix("#endif") }
        #expect(lastGuard == "#if os(iOS) || os(visionOS)")
        let planner = try Self.source("NyxVision/Window/PlannerWindow.swift")
        #expect(planner.contains("UsualCloudsNote(") && planner.contains("note.estimate"))
        // The same sentence the iPhone shows under Parks for a night past the forecast.
        let jotr = try park("jotr"), evening = jotr.date(jotr.currentNight(at: .now), addingDays: 20)
        let night = NightPlanner.night(park: jotr, sky: AstronomyEngine().conditions(for: jotr, on: evening), forecast: nil, detail: nil, now: .now)
        let note = try #require(UsualCloudsNote([night]))
        #expect(note.estimate == "Estimate: no cloud forecast yet. Usual clouds count instead.")
    }

    /// The app's "No true darkness at … in the next … nights." and Siri's longer answer open with the same
    /// words, plural forms included, in every language and in both String Catalogs.
    @Test(arguments: ["Nyx/Resources/Localizable.xcstrings", "NyxVision/Resources/Localizable.xcstrings"])
    func theNoDarknessSentenceReadsAsSiriSaysItInEveryLanguage(path: String) throws {
        let catalog = try #require(try JSONSerialization.jsonObject(with: Data(Self.source(path).utf8)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let short = "No true darkness at %@ in the next %lld nights."
        let shown = try #require(strings[short]?["localizations"] as? [String: [String: Any]])
        let said = try #require(strings[short+" The best is %@, %lld out of 100."]?["localizations"] as? [String: [String: Any]])
        for language in ["en", "es", "de", "fr", "ja"] {
            let one = try #require(shown[language]), other = try #require(said[language])
            let sentence = try #require((one["stringUnit"] as? [String: String])?["value"])
            let answer = try #require((other["stringUnit"] as? [String: String])?["value"])
            #expect(answer.hasPrefix(sentence) && answer.count > sentence.count, "\(language)")
            #expect(NSDictionary(dictionary: try #require(one["substitutions"] as? [String: Any]))
                .isEqual(to: try #require(other["substitutions"] as? [String: Any])), "\(language)")
        }
    }

    /// A fill under words (a selected or best row) stays at 10% ink or less through night vision's red, where
    /// a brighter one takes the words on it under 4.5:1 for protan eyes: an outline or a ring marks it instead.
    /// Words on more than 5% are in ink: secondary text falls to 4.40:1 at 10%. The widget, Ask Nyx's cited
    /// row and Vision Pro's button write their fills another way and are checked by hand.
    @Test func fillsUnderWordsStayFaintInNightVision() throws {
        var found = 0
        for file in try Self.shippingSources() {
            for match in file.text.matches(of: #/fill\(palette\.ink\.opacity\(palette\.nightVision \? (0?\.[0-9]+)/#) {
                let opacity = try #require(Double(match.1))
                #expect(opacity <= 0.1, "\(file.path) fills with \(opacity) in night vision")
                found += 1
            }
        }
        #expect(found >= 5, "the fills are written another way now: \(found)")
    }

    /// Every Park Service night-access title and note is read in each language: its catalog key is the exact
    /// English, so an edited note with no new translation fails here. A text with no key shows its English.
    @Test func nightAccessNotesAreTranslatedFromTheirExactEnglish() throws {
        let catalog = try #require(try JSONSerialization.jsonObject(with: Data(Self.source("Nyx/Resources/Localizable.xcstrings").utf8)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let file = try #require(try JSONSerialization.jsonObject(with: Data(Self.source("Nyx/Resources/night-access.json").utf8)) as? [String: Any])
        let parks = try #require(file["parks"] as? [String: [[String: Any]]])
        var read = 0
        for (park, rules) in parks {
            for rule in rules {
                for field in ["title", "note"] {
                    let english = try #require(rule[field] as? String)
                    #expect(!english.contains("NPS"), "\(park): the fixed name is the Park Service")
                    let entry = try #require(strings["night.\(english)"]?["localizations"] as? [String: [String: Any]], "\(park) \(field) has no key: \(english)")
                    func value(_ language: String) -> String? { (entry[language]?["stringUnit"] as? [String: String])?["value"] }
                    #expect(value("en") == english, "\(park) \(field)")
                    for language in ["es", "de", "fr", "ja"] { #expect(value(language)?.isEmpty == false && value(language) != english, "\(park) \(field) \(language)") }
                    read += 1
                }
            }
        }
        #expect(read > 0)
    }

    /// Every step-free note a viewing spot shows is read in each language, under its exact English, and says
    /// what it means to a visitor rather than to whoever wrote the record ("Same page:", "Evidence covers…").
    @Test func stepFreeNotesAreTranslatedFromTheirExactEnglish() throws {
        let catalog = try #require(try JSONSerialization.jsonObject(with: Data(Self.source("Nyx/Resources/Localizable.xcstrings").utf8)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        struct File: Decodable { let spots: [SpotAccess] }
        let shown = try JSONDecoder().decode(File.self, from: Data(Self.source("Nyx/Resources/accessible-spots.json").utf8)).spots.filter { $0.summary != nil }
        var read = 0
        for access in shown {
            guard let english = access.note else { continue }
            for draft in ["Same page", "Same section", "Evidence", "NPS"] { #expect(!english.contains(draft), "\(access.spot): \(english)") }
            let entry = try #require(strings["step.\(english)"]?["localizations"] as? [String: [String: Any]], "\(access.spot) has no key: \(english)")
            func value(_ language: String) -> String? { (entry[language]?["stringUnit"] as? [String: String])?["value"] }
            #expect(value("en") == english, "\(access.spot)")
            for language in ["es", "de", "fr", "ja"] { #expect(value(language)?.isEmpty == false && value(language) != english, "\(access.spot) \(language)") }
            read += 1
        }
        #expect(read > 0)
    }

    /// Vision Pro's night keeps its two sky sections together, the viewing spots after them; and its
    /// park list moves to a new ranking on the shared spring, not at all under Reduce Motion. No
    /// test target runs the headset's views, so these read the source.
    @Test func visionKeepsTheSkyTogetherAndMovesItsListCalmly() throws {
        let detail = try Self.source("NyxVision/Window/NightDetail.swift")
        let up = try #require(detail.range(of: "                        whatsUp(plan)\n")), sky = try #require(detail.range(of: "SkyNow(plan: plan)"))
        let spots = try #require(detail.range(of: "ViewingSpots(park: plan.park)"))
        #expect(up.lowerBound < sky.lowerBound && sky.lowerBound < spots.lowerBound)
        let planner = try Self.source("NyxVision/Window/PlannerWindow.swift")
        #expect(planner.contains(".animation(reduceMotion ? nil : NyxMotion.spring, value: order)") && planner.contains("proxy.scrollTo(selected)"))
    }

    /// Vision Pro's written sky gives "Forecast clouds" a value with no full stop, as every other value
    /// in that list, in the rows' own words (`basisLabel`); the immersive sky still speaks the sentence.
    @Test func visionCloudValueHasNoFullStop() throws {
        let jotr = try park("jotr"), evening = jotr.date(jotr.currentNight(at: .now), addingDays: 20)
        let night = NightPlanner.night(park: jotr, sky: AstronomyEngine().conditions(for: jotr, on: evening), forecast: nil, detail: nil, now: .now)
        #expect(night.basisLabel == "No cloud forecast yet" && night.noForecastSentence == "No cloud forecast yet.")
        let detail = try Self.source("NyxVision/Window/NightDetail.swift")
        #expect(detail.contains("plan.cloudValue(at: moment.date)") && !detail.contains("plan.cloudLine(at: moment.date)"))
        let model = try Self.source("NyxVision/App/VisionModel.swift")
        #expect(model.contains("(sentence ? night.noForecastSentence : night.noForecastLabel)"))
        #expect(night.noForecastLabel == night.basisLabel)
    }
    /// Only a night on the usual clouds has a "no forecast" label. An early look has a forecast: an hour it
    /// has no value for is said as that, never as "Early look" in place of a cloud amount.
    @Test func anEarlyLookIsNeverSaidAsACloudAmount() throws {
        let jotr = try park("jotr"), now = Date(timeIntervalSince1970: 1_796_158_800)
        let first = (floor(now.timeIntervalSince1970/3600)-24)*3600, hours = (0..<(20*24)).map { first+Double($0)*3600 }
        let forecast = Forecast(updated: now, times: hours, clouds: hours.map { _ in 20 })
        func night(_ days: Int) -> Night {
            NightPlanner.night(park: jotr, sky: AstronomyEngine().conditions(for: jotr, on: jotr.date(jotr.currentNight(at: now), addingDays: days)), forecast: forecast, detail: nil, now: now)
        }
        let early = night(6)
        try #require(early.basis.isEarlyLook)
        #expect(early.basisLabel != nil && early.noForecastLabel == nil && early.noForecastSentence == nil)
        #expect(night(0).noForecastLabel == nil && night(15).noForecastLabel == night(15).basisLabel)
    }
    /// Round 4 on Vision Pro: the Moon opens on the planner's night, the launch ranking does not scroll
    /// the list, Handoff and Siri wait for an open sheet, and the Little Dipper stands apart from the
    /// sky glow's note. No test target runs the headset's views, so these read the source.
    @Test func visionOpensWhereItWasAsked() throws {
        let moon = try Self.source("NyxVision/Moon/MoonVolume.swift")
        #expect(moon.contains("MoonVolumeNight.opening(planner: VisionDebug.moonNights ?? model.nightOffset)") && moon.contains("min(lastNight, max(0, nights))"))
        let planner = try Self.source("NyxVision/Window/PlannerWindow.swift")
        // Asked for again with the Moon already out, it turns to the planner's night once more.
        #expect(planner.contains("model.moonAsked += 1; openWindow(id: MoonVolume.id)") && moon.contains(".onChange(of: model.moonAsked) { nights = MoonVolumeNight.opening(planner: model.nightOffset) }"))
        #expect(planner.contains("guard ranked else { ranked = true; return }"))
        #expect(planner.contains("uncovered { model.open(handoff) }") && planner.contains("guard !showCredits, !showPrivacy, afterSheet == nil"))
        #expect(planner.components(separatedBy: "onDismiss: sheetClosed").count == 3 && planner.contains("Night sky by boat or plane"))
        let detail = try Self.source("NyxVision/Window/NightDetail.swift")
        #expect(detail.contains("note: Park.bortleNote, aside: dipper?.sentence") && detail.contains("GettingThere(park: park)"))
    }
}
