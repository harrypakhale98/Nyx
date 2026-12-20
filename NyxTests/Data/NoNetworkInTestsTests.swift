import Foundation
import Testing

/// No unit test reaches a real server (tests pass offline, and a test must never ask
/// NOAA, Open-Meteo or the NPS, or write a backoff the app then obeys). Five services default to the
/// real transport (`SafeHTTP.shared`): the weather, the parks' store, the forecast detail, the aurora and
/// the summit layers. A `PlanModel` built without one of them gets the real one, and so does a service
/// built without `transport:`. This reads every test file and holds each call site to an injected
/// transport; `Offline` in TestSupport gives the stubs.
struct NoNetworkInTestsTests {
    static let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let services = ["WeatherService", "ParkStore", "ForecastDetailService", "AuroraService", "SummitLayerService"]
    /// What a `PlanModel` must be given in a test: the four services that reach a host, and its own defaults.
    static let modelArguments = ["weather:", "parkStore:", "detail:", "aurora:", "defaults:"]

    struct Finding: Equatable, CustomStringConvertible {
        let file: String, line: Int, call: String, missing: [String]
        var description: String { "\(file):\(line) \(call) needs \(missing.joined(separator: " "))" }
    }

    /// Calls in `source` that could reach a real host: a `PlanModel(` without its services or defaults,
    /// or a networked service without `transport:`. Comments and string contents are ignored.
    static func findings(in source: String, file: String) -> [Finding] {
        let code = blankingCommentsAndStrings(source)
        let characters = Array(code)
        var found: [Finding] = []
        for name in ["PlanModel"] + services {
            let opener = Array(name + "(")
            var index = 0
            while index + opener.count <= characters.count {
                defer { index += 1 }
                guard Array(characters[index..<index+opener.count]) == opener else { continue }
                // A whole identifier, and a call rather than a declaration (`init(`, `func PlanModel(`).
                if index > 0, let before = characters[index-1].unicodeScalars.first,
                   CharacterSet.alphanumerics.contains(before) || before == "_" || before == "." { continue }
                var end = index + opener.count, depth = 1
                while end < characters.count, depth > 0 {
                    if characters[end] == "(" { depth += 1 } else if characters[end] == ")" { depth -= 1 }
                    end += 1
                }
                let call = String(characters[index..<end])
                let line = characters[..<index].filter { $0 == "\n" }.count + 1
                let needed = name == "PlanModel" ? modelArguments : ["transport:"]
                // Labels at the call's own level only: `transport:` inside a nested service does not count for the model.
                let labels = topLevelLabels(call.dropFirst(opener.count).dropLast())
                let missing = needed.filter { !labels.contains(String($0.dropLast())) }
                if !missing.isEmpty { found.append(Finding(file: file, line: line, call: String(call.prefix(80)), missing: missing)) }
            }
        }
        return found
    }

    static func topLevelLabels(_ arguments: Substring) -> Set<String> {
        var labels: Set<String> = [], depth = 0, current = ""
        func take() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if let colon = trimmed.firstIndex(of: ":") {
                let label = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
                if !label.isEmpty, label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) { labels.insert(label) }
            }
            current = ""
        }
        for character in arguments {
            if "([{".contains(character) { depth += 1 } else if ")]}".contains(character) { depth -= 1 }
            if character == ",", depth == 0 { take() } else { current.append(character) }
        }
        take()
        return labels
    }

    /// The source with comments and string literals' contents replaced by spaces (newlines kept).
    static func blankingCommentsAndStrings(_ source: String) -> String {
        var out = "", characters = Array(source), index = 0
        while index < characters.count {
            let c = characters[index], next = index+1 < characters.count ? characters[index+1] : " "
            if c == "/", next == "/" {
                while index < characters.count, characters[index] != "\n" { out.append(" "); index += 1 }
            } else if c == "/", next == "*" {
                while index < characters.count, !(characters[index] == "*" && index+1 < characters.count && characters[index+1] == "/") {
                    out.append(characters[index] == "\n" ? "\n" : " "); index += 1
                }
                out.append("  "); index += 2
            } else if c == "\"" {
                out.append("\""); index += 1
                while index < characters.count, characters[index] != "\"" {
                    if characters[index] == "\\" { out.append(" "); index += 1 }
                    if index < characters.count { out.append(characters[index] == "\n" ? "\n" : " "); index += 1 }
                }
                out.append("\""); index += 1
            } else { out.append(c); index += 1 }
        }
        return out
    }

    /// Every model and networked service the unit tests build takes an injected transport, and every
    /// model its own defaults. The scan must read the suite (hundreds of files, the models among them).
    @Test func everyTestModelAndServiceIsOffline() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.tests, includingPropertiesForKeys: nil))
        var findings: [Finding] = [], read = 0, models = 0
        for case let url as URL in files where url.pathExtension == "swift" && url.lastPathComponent != "NoNetworkInTestsTests.swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            read += 1
            models += source.components(separatedBy: "PlanModel(").count - 1
            findings += Self.findings(in: source, file: url.lastPathComponent)
        }
        #expect(read > 120 && models > 50, "read \(read) files, \(models) models")
        #expect(findings.isEmpty, "Calls that can reach a real server:\n\(findings.map(\.description).joined(separator: "\n"))")
    }

    /// Every journal editor a test builds keeps its draft in defaults of its own: one on the app's
    /// standard defaults could bring back a draft left on the simulator, and its save would delete it.
    @Test func everyTestJournalEditorHasItsOwnDefaults() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.tests, includingPropertiesForKeys: nil))
        var editors = 0, unkept: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" && url.lastPathComponent != "NoNetworkInTestsTests.swift" {
            let code = Self.blankingCommentsAndStrings(try String(contentsOf: url, encoding: .utf8))
            for (index, line) in code.components(separatedBy: "\n").enumerated() {
                for call in line.components(separatedBy: "JournalEditorModel(").dropFirst() {
                    editors += 1
                    let arguments = call.prefix { $0 != ")" }
                    if !arguments.contains("defaults:") { unkept.append("\(url.lastPathComponent):\(index+1)") }
                }
            }
        }
        #expect(editors > 20, "read \(editors) editors")
        #expect(unkept.isEmpty, "Journal editors on the standard defaults: \(unkept)")
    }

    /// The scan sees each way a test could reach the network, and lets the offline forms through.
    @Test func theScanSeesARealTransport() {
        let leaking = [
            "let model = PlanModel()",
            "let model = PlanModel(defaults: isolatedDefaults())",
            "let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, defaults: isolatedDefaults())",
            "let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora)",
            "let service = AuroraService(persist: false)",
            "let weather = WeatherService(persist: false, backoff: HostBackoff(file: nil))",
            "let layers = SummitLayerService()",
            // `transport:` inside a nested service is not the model's aurora.
            "let model = PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: Offline.parks, detail: Offline.detail, defaults: isolatedDefaults())",
        ]
        for source in leaking { #expect(Self.findings(in: source, file: "x").count >= 1, "\(source)") }
        let offline = [
            "let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults())",
            "let service = AuroraService(transport: StubHTTP([:]), persist: false)",
            "let model = PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: ParkStore(transport: http, persist: false),\n detail: Offline.detail, aurora: Offline.aurora, defaults: defaults)",
            "// PlanModel() in a comment\nlet text = \"PlanModel()\"",
            "init(service: AuroraService) {}",
        ]
        for source in offline { #expect(Self.findings(in: source, file: "x").isEmpty, "\(source): \(Self.findings(in: source, file: "x"))") }
    }
}
