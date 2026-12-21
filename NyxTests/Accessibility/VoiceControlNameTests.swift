import Foundation
import SwiftUI
import Testing
@testable import Nyx

/// Voice Control ("names it can say"): a person who drives the iPhone by voice says a
/// control's name ("Tap Clear search"). A control whose only visible label is a glyph has no words on
/// screen, so it needs a name of its own: `.accessibilityLabel`, `.accessibilityInputLabels`, or a
/// `Label("words", systemImage:)` whose words are the name. This reads the iOS app's SwiftUI source
/// (`Nyx/Views`, `DesignSystem`, `Intents`, `App`) from the repository, finds every `Button`, `Menu`,
/// `Toggle`, `Link`, `ShareLink`, `NavigationLink` and `.onTapGesture` whose label is only an image,
/// and requires that name. `NyxUITests/VoiceControlNameUITests` checks the same promise on screen.
///
/// The scanner reads label closures one level deep: a label built by a helper or a custom view (a row,
/// `glyph("Next night", …)`) counts as words, since it is the helper's own source that draws them.
struct VoiceControlNameTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folders = ["Nyx/Views", "Nyx/DesignSystem", "Nyx/Intents", "Nyx/App"]

    /// Controls the scan finds with a glyph and no sayable name, kept here until they are fixed, each with
    /// the reason it is still unnamed. Keyed by `VoiceControlScan.Control.key` (file, then the control's
    /// opening source), so an unrelated edit that moves a line does not move the key. A new gap fails the
    /// test, and so does a fixed one still listed: the list is always exactly what the app has.
    /// Empty on 2026-12-15: every icon-only control in the iOS app carries a name.
    static let knownGaps: [String: String] = [:]

    static func scanApp() throws -> [VoiceControlScan.Control] {
        var found: [VoiceControlScan.Control] = []
        for folder in folders {
            let base = root.appending(path: folder)
            let files = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil), "\(folder) is missing")
            for case let url as URL in files where url.pathExtension == "swift" {
                let path = String(url.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                found += VoiceControlScan.controls(in: try String(contentsOf: url, encoding: .utf8), path: path)
            }
        }
        return found
    }

    /// Every icon-only control in the iOS app has a name a person can say. The scan must see the app
    /// (hundreds of controls, the glyph buttons that are named among them), so a broken path or a
    /// scanner that reads nothing cannot pass by finding no gaps.
    @Test func everyIconOnlyControlHasASayableName() throws {
        let controls = try Self.scanApp()
        #expect(controls.count > 250, "The scan read \(controls.count) controls; the iOS app has about 300")
        // Glyph buttons named by `.accessibilityLabel`, seen as glyphs: the scanner reads icon-only labels in real source.
        #expect(controls.contains { $0.path.hasSuffix("DesignSystem/Layout/Search.swift") && $0.kind == "Button" && $0.verdict == .namedIcon },
                "The search field's clear button (an xmark glyph named \"Clear search\") was not seen as a named glyph")
        #expect(controls.contains { $0.path.hasSuffix("Views/Plan/CalendarView.swift") && $0.excerpt.contains("chevron.backward") && $0.verdict == .namedIcon },
                "The calendar's previous-month chevron was not seen as a named glyph")
        let gaps = controls.filter(\.isGap)
        let listing = gaps.map { "\($0.path):\($0.line) \($0.kind) [\($0.verdict.rawValue)] \($0.excerpt)" }.joined(separator: "\n")
        #expect(Set(gaps.map(\.key)) == Set(Self.knownGaps.keys), "Controls without a sayable name:\n\(listing)")
        for (key, reason) in Self.knownGaps { #expect(!reason.isEmpty, "\(key) is listed without a reason") }
    }

    /// A menu that shows only its choice ("300 mi") answers to that and to its title, which the map writes nowhere.
    /// No test can read input labels on screen, so the names are checked here, and the source for where they are set.
    @MainActor @Test func aMenuShowingItsChoiceAnswersToBothNames() throws {
        // The choice arrives as words already in the person's language, so it is a plain string, as in the app;
        // a Text made from a string and one made from a literal (a key) never compare equal, whatever the words.
        let choice = "300 mi"
        let menu = WrappingMenuPicker(title: "Map area", selection: .constant(1), current: choice) { EmptyView() }
        #expect(menu.inputNames == [Text("Map area"), Text(choice)])
        #expect(menu.inputNames.count == 2)
        let source = try String(contentsOf: Self.root.appending(path: "Nyx/Views/Tonight/TonightMapView.swift"), encoding: .utf8)
        #expect(source.contains("control.accessibilityLabel(title).accessibilityValue(current).accessibilityInputLabels(inputNames)"),
                "The menu's names are not set on both of its forms")
    }

    /// The scanner flags each shape of unnamed glyph control (a label closure, an action initialiser, a
    /// menu, a toggle, a share link, a navigation link holding a stack of glyphs, a tapped image, an empty
    /// title) and never trusts a name that is only in a comment or a string.
    @Test func theScanFlagsUnnamedGlyphControls() {
        let unnamed = [
            "Button { close() } label: { Image(systemName: \"xmark\") }",
            "Button(action: share) {\n    Image(systemName: \"square.and.arrow.up\").font(.title)\n}\n.buttonStyle(.plain)",
            "Button(role: .destructive) { remove() } label: { Image(systemName: \"trash\").accessibilityHidden(true) }",
            "Menu { Button(\"Share\") { } } label: { Image(systemName: \"ellipsis.circle\") }",
            "Toggle(isOn: $on) { Image(systemName: \"flashlight.on.circle\") }",
            "ShareLink(item: url) { Image(systemName: \"square.and.arrow.up\") }",
            "NavigationLink(value: 1) {\n    HStack { Image(systemName: \"moon\"); Spacer() }\n}",
            "Image(systemName: \"star\").font(.title).onTapGesture { save() }",
            "Button(\"\") { save() }",
            "Button { } label: { Label(\"\", systemImage: \"plus\") }",
            "Button { } label: { if on { Image(systemName: \"a\") } else { Image(systemName: \"b\") } }",
            // A name in a comment or a string is no name.
            "Button { close() } label: { Image(systemName: \"xmark\") } // .accessibilityLabel(\"Close\")",
            "Button { close() } label: { Image(systemName: \"xmark\") }.help(\".accessibilityLabel(\\\"Close\\\")\")",
        ]
        for source in unnamed {
            let found = VoiceControlScan.controls(in: source, path: "inline")
            let flagged = found.contains { $0.isGap }
            #expect(flagged, "Not flagged: \(source) → \(found.map(\.verdict))")
        }
    }

    /// And it passes each way a glyph control is properly named, so a clean app is not a scanner that
    /// flags nothing and nothing it flags is noise.
    @Test func theScanPassesNamedGlyphControls() {
        let named = [
            "Button { close() } label: { Image(systemName: \"xmark\") }.accessibilityLabel(\"Close\")",
            "Button { close() } label: { Image(systemName: \"xmark\") }\n    .buttonStyle(.plain)\n    .accessibilityInputLabels([Text(\"Close\")])",
            "Button { close() } label: { Image(systemName: \"xmark\").accessibilityLabel(\"Close\") }",
            "Button { close() } label: { Label(\"Close\", systemImage: \"xmark\").labelStyle(.iconOnly) }",
            "Button(\"Close\", systemImage: \"xmark\") { close() }.labelStyle(.iconOnly)",
            "Button(role: .close) { dismiss() }",
            "ShareLink(item: url)",
            "Toggle(\"Night vision\", isOn: $on)",
            "Link(destination: url) { ExternalRow(title: \"Privacy policy\") }",
            "NavigationLink { Detail() } label: { HStack { Image(systemName: \"globe\"); Text(\"World\") } }",
            "Image(systemName: \"star\").onTapGesture { save() }.accessibilityLabel(\"Save\")",
            "Menu(\"More\") { Button(\"Share\") { } }",
        ]
        for source in named {
            let found = VoiceControlScan.controls(in: source, path: "inline")
            #expect(!found.isEmpty, "No control read in: \(source)")
            let flagged = found.contains { $0.isGap }
            #expect(!flagged, "Flagged: \(source) → \(found.map(\.verdict))")
        }
        // The icon-only shape is still recognised when named, so `namedIcon` is a real reading, not a default.
        #expect(VoiceControlScan.controls(in: named[0], path: "inline").first?.verdict == .namedIcon)
    }
}

// MARK: - The scan

/// A small reader for SwiftUI source: enough to find a control, the label it shows, and the modifiers
/// chained on it. Comments and string contents are blanked first (same length, so lines and offsets
/// hold), so a brace or a modifier name inside text is never read as code.
enum VoiceControlScan {
    enum Verdict: String, Sendable {
        /// A string title (`Button("Done")`), or a system label (`Button(role: .close)`, a bare `ShareLink`).
        case titled, systemLabel
        /// The label closure draws words (`Text`, `Label`, a named image).
        case words
        /// Only glyphs, named on the control by `.accessibilityLabel` or `.accessibilityInputLabels`.
        case namedIcon
        /// No glyph-only label, and named on the control.
        case named
        /// A helper or custom view the scan does not open (`ParkRow(…)`, `glyph("Next night", …)`).
        case custom
        /// A tap on something other than a lone glyph, or a named one.
        case tapOther, tapNamed
        /// Gaps: glyphs and no name; an empty title; nothing at all to name it; a tapped glyph with no name.
        case unnamedIcon, emptyTitle, unnamed, unnamedTap
    }
    struct Control: Sendable {
        let path: String
        let line: Int
        let kind: String
        let verdict: Verdict
        /// The control's source, whitespace collapsed, at most 160 characters.
        let excerpt: String
        var isGap: Bool { [.unnamedIcon, .emptyTitle, .unnamed, .unnamedTap].contains(verdict) }
        var key: String { "\(path)|\(excerpt.prefix(60))" }
    }

    static let kinds: Set<String> = ["Button", "Menu", "Toggle", "Link", "ShareLink", "NavigationLink"]
    static let naming = [".accessibilityLabel(", ".accessibilityInputLabels("].map { Array($0.utf8) }
    static let stacks: Set<String> = ["HStack", "VStack", "ZStack", "Group", "ViewThatFits", "LazyHStack", "LazyVStack", "ForEach"]
    static let neutral: Set<String> = ["Spacer", "Circle", "Capsule", "Rectangle", "RoundedRectangle", "Ellipse", "Color", "Divider", "EmptyView"]
    /// Since iOS 26 `Button(role:action:)` draws the system's own words for these roles.
    static let systemRoles: Set<String> = [".close", ".cancel", ".confirm"]

    private static let space = UInt8(ascii: " "), tab = UInt8(ascii: "\t"), newline = UInt8(ascii: "\n"), ret = UInt8(ascii: "\r")
    private static let slash = UInt8(ascii: "/"), star = UInt8(ascii: "*"), quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
    private static let masked = UInt8(ascii: "x"), dot = UInt8(ascii: "."), colon = UInt8(ascii: ":"), semicolon = UInt8(ascii: ";"), comma = UInt8(ascii: ",")
    private static let openers: [UInt8: UInt8] = [UInt8(ascii: "("): UInt8(ascii: ")"), UInt8(ascii: "{"): UInt8(ascii: "}"), UInt8(ascii: "["): UInt8(ascii: "]")]
    private static let closers: [UInt8: UInt8] = [UInt8(ascii: ")"): UInt8(ascii: "("), UInt8(ascii: "}"): UInt8(ascii: "{"), UInt8(ascii: "]"): UInt8(ascii: "[")]

    // MARK: Reading

    /// Every control and tapped view in one file.
    static func controls(in source: String, path: String) -> [Control] {
        let original = Array(source.utf8), m = mask(original)
        var found: [Control] = []
        func line(_ i: Int) -> Int { m[..<i].reduce(1) { $1 == newline ? $0+1 : $0 } }
        func excerpt(_ a: Int, _ b: Int) -> String {
            String(String(decoding: original[a..<min(b, original.count)], as: UTF8.self).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160))
        }
        var i = 0
        while i < m.count {
            guard isIdentStart(m[i]), i == 0 || !(isIdent(m[i-1]) || m[i-1] == dot) else { i += 1; continue }
            var e = i
            while e < m.count, isIdent(m[e]) { e += 1 }
            let name = text(m, i, e)
            let after = skip(m, e)
            if kinds.contains(name), after < m.count, m[after] == UInt8(ascii: "(") || m[after] == UInt8(ascii: "{") {
                let parsed = parse(m, from: e)
                found.append(Control(path: path, line: line(i), kind: name, verdict: verdict(kind: name, parsed, m: m, start: i), excerpt: excerpt(i, parsed.end)))
            }
            i = e
        }
        // Taps: the view a `.onTapGesture` is chained on, and that view's whole chain.
        let tap = Array(".onTapGesture".utf8)
        var t = 0
        while let at = find(tap, in: m, from: t) {
            t = at + tap.count
            guard t >= m.count || !isIdent(m[t]), let (start, name) = tapBase(m, at) else { continue }
            let parsed = parse(m, from: start + name.utf8.count)
            let whole = Array(m[start..<parsed.end])
            let drawn: Set<Part> = name == "Image" ? [.icon] : stacks.contains(name) ? (parsed.trailing.first.map { classify($0.body) } ?? []) : [.other]
            let verdict: Verdict = named(whole) ? .tapNamed : iconOnly(drawn) ? .unnamedTap : .tapOther
            found.append(Control(path: path, line: line(at), kind: ".onTapGesture", verdict: verdict, excerpt: excerpt(start, parsed.end)))
        }
        return found
    }

    private static func verdict(kind: String, _ c: Parsed, m: [UInt8], start: Int) -> Verdict {
        let whole = Array(m[start..<c.end])
        switch label(kind: kind, c) {
        case .title(let title): return trimmed(title) == Array("\"\"".utf8) ? .emptyTitle : .titled
        case .system: return .systemLabel
        case .closure(let body):
            let drawn = classify(body)
            if iconOnly(drawn) { return named(whole) ? .namedIcon : .unnamedIcon }
            if drawn.contains(.words) { return .words }
            if named(whole) { return .named }
            return drawn.isSubset(of: [.neutral]) ? .unnamed : .custom
        case .none: return named(whole) ? .named : .unnamed
        }
    }

    enum Part: Sendable { case icon, words, other, neutral }
    static func iconOnly(_ parts: Set<Part>) -> Bool { parts.contains(.icon) && !parts.contains(.words) && !parts.contains(.other) }

    private enum Shown { case title([UInt8]), system, closure([UInt8]), none }
    /// What names a control: a string title, the system's own label, or a label closure.
    private static func label(kind: String, _ c: Parsed) -> Shown {
        let positional = c.args.filter { $0.label == nil }.map(\.body)
        var labelled: [String: [UInt8]] = [:]
        for arg in c.args { if let name = arg.label { labelled[name] = arg.body } }
        if let first = positional.first, trimmed(first).first != UInt8(ascii: "{") { return .title(first) }
        if let verbatim = labelled["verbatim"] { return .title(verbatim) }
        if let closure = labelled["label"] {
            var body = trimmed(closure)
            if body.first == UInt8(ascii: "{"), body.last == UInt8(ascii: "}") { body = Array(body.dropFirst().dropLast()) }
            return .closure(body)
        }
        if let closure = c.trailing.first(where: { $0.label == "label" }) { return .closure(closure.body) }
        let bare = c.trailing.filter { $0.label == nil }.map(\.body)
        if kind == "Button" {
            if let role = labelled["role"], systemRoles.contains(text(trimmed(role))), labelled["action"] == nil { return .system }
            if labelled["action"] != nil || labelled["intent"] != nil, let first = bare.first { return .closure(first) }
            return .none
        }
        if kind == "Menu" { return .none }
        if kind == "ShareLink", bare.isEmpty { return .system }
        return bare.first.map(Shown.closure) ?? .none
    }

    /// What a label body draws, view by view: glyphs, words, something the scan does not open, or decoration.
    static func classify(_ body: [UInt8]) -> Set<Part> {
        var parts: Set<Part> = []
        for whole in segments(body) {
            let segment = dropCase(whole)
            guard !segment.isEmpty else { continue }
            if named(segment) { parts.insert(.words); continue }
            var e = 0
            while e < segment.count, isIdent(segment[e]) { e += 1 }
            let head = text(segment, 0, e)
            switch head {
            case "if", "else", "switch", "guard": for block in blocks(segment) { parts.formUnion(classify(block)) }
            case "let", "var": continue
            case _ where stacks.contains(head): if let block = blocks(segment).first { parts.formUnion(classify(block)) }
            case "Image": parts.insert(.icon)
            // `Label("", systemImage:)` shows a glyph and names nothing.
            case "Label": parts.insert(text(segment).hasPrefix("Label(\"\"") ? .icon : .words)
            case "Text": parts.insert(.words)
            case _ where neutral.contains(head): parts.insert(.neutral)
            default: parts.insert(.other)
            }
        }
        return parts
    }

    // MARK: Parsing

    struct Argument { let label: String?; let body: [UInt8] }
    struct Parsed { var args: [Argument] = []; var trailing: [Argument] = []; var end = 0 }

    /// From just after a control's name: its arguments, trailing closures (`label:` and the like may
    /// start on the next line), then every modifier chained on it.
    static func parse(_ m: [UInt8], from start: Int) -> Parsed {
        var p = Parsed(), i = skip(m, start, newlines: false)
        if i < m.count, m[i] == UInt8(ascii: "(") {
            let end = match(m, i)
            p.args = split(Array(m[(i+1)..<max(i+1, end-1)]))
            i = end
        }
        var j = skip(m, i, newlines: false)
        if j < m.count, m[j] == UInt8(ascii: "{") {
            let end = match(m, j)
            p.trailing.append(Argument(label: nil, body: Array(m[(j+1)..<max(j+1, end-1)])))
            i = end
            while true {
                j = skip(m, i)
                guard j < m.count, isIdentStart(m[j]) else { break }
                var e = j
                while e < m.count, isIdent(m[e]) { e += 1 }
                var k = skip(m, e, newlines: false)
                guard k < m.count, m[k] == colon, !(k+1 < m.count && m[k+1] == colon) else { break }
                k = skip(m, k+1)
                guard k < m.count, m[k] == UInt8(ascii: "{") else { break }
                let end = match(m, k)
                p.trailing.append(Argument(label: text(m, j, e), body: Array(m[(k+1)..<max(k+1, end-1)])))
                i = end
            }
        }
        // The modifier chain: `.name`, its arguments, a trailing closure.
        while true {
            j = skip(m, i)
            guard j+1 < m.count, m[j] == dot, isIdentStart(m[j+1]) else { break }
            var k = j+1
            while k < m.count, isIdent(m[k]) { k += 1 }
            if k < m.count, m[k] == UInt8(ascii: "(") { k = match(m, k) }
            let brace = skip(m, k, newlines: false)
            if brace < m.count, m[brace] == UInt8(ascii: "{") { k = match(m, brace) }
            i = k
        }
        p.end = i
        return p
    }

    /// The view a modifier is chained on, walking back over the chain: its start and its name.
    static func tapBase(_ m: [UInt8], _ dotIndex: Int) -> (Int, String)? {
        var i = dotIndex
        while true {
            var j = i-1
            while j >= 0, [space, tab, newline, ret].contains(m[j]) { j -= 1 }
            guard j >= 0 else { return nil }
            while j >= 0, let open = closers[m[j]] {
                let close = m[j]
                var depth = 0, k = j
                while k >= 0 {
                    if m[k] == close { depth += 1 } else if m[k] == open { depth -= 1; if depth == 0 { break } }
                    k -= 1
                }
                j = k-1
                while j >= 0, m[j] == space || m[j] == tab { j -= 1 }
            }
            let end = j+1
            while j >= 0, isIdent(m[j]) { j -= 1 }
            guard end > j+1 else { return nil }
            var k = j
            while k >= 0, [space, tab, newline, ret].contains(m[k]) { k -= 1 }
            if k >= 0, m[k] == dot { i = k; continue }
            return (j+1, text(m, j+1, end))
        }
    }

    /// Top-level argument split, each as `label: value` or a bare value.
    static func split(_ inner: [UInt8]) -> [Argument] {
        var parts: [[UInt8]] = [], depth = 0, start = 0
        for (k, byte) in inner.enumerated() {
            if openers[byte] != nil { depth += 1 } else if closers[byte] != nil { depth -= 1 } else if byte == comma, depth == 0 { parts.append(Array(inner[start..<k])); start = k+1 }
        }
        parts.append(Array(inner[start...]))
        return parts.map(trimmed).filter { !$0.isEmpty }.map { part in
            var e = 0
            while e < part.count, isIdent(part[e]) { e += 1 }
            let c = skip(part, e, newlines: false)
            if e > 0, isIdentStart(part[0]), c < part.count, part[c] == colon, !(c+1 < part.count && part[c+1] == colon) {
                return Argument(label: text(part, 0, e), body: trimmed(Array(part[(c+1)...])))
            }
            return Argument(label: nil, body: part)
        }
    }

    /// The views of a builder body: split at newlines and semicolons outside brackets; a line that
    /// starts with `.`, `?` or `:` carries on the one before (a modifier chain, a ternary).
    static func segments(_ body: [UInt8]) -> [[UInt8]] {
        var out: [[UInt8]] = [], depth = 0, start = 0
        for i in body.indices {
            let byte = body[i]
            if openers[byte] != nil { depth += 1 } else if closers[byte] != nil { depth -= 1 } else if depth == 0, byte == newline || byte == semicolon {
                let next = skip(body, i+1)
                if byte == semicolon || !(next < body.count && [dot, UInt8(ascii: "?"), colon].contains(body[next])) {
                    out.append(Array(body[start..<i])); start = i+1
                }
            }
        }
        out.append(Array(body[start...]))
        return out.map(trimmed).filter { !$0.isEmpty }
    }

    /// Every top-level `{ … }` in a segment, as bodies (the branches of an `if`, a stack's content).
    static func blocks(_ segment: [UInt8]) -> [[UInt8]] {
        var out: [[UInt8]] = [], i = 0
        while i < segment.count {
            if segment[i] == UInt8(ascii: "(") || segment[i] == UInt8(ascii: "[") { i = match(segment, i); continue }
            if segment[i] == UInt8(ascii: "{") { let e = match(segment, i); out.append(Array(segment[(i+1)..<max(i+1, e-1)])); i = e; continue }
            i += 1
        }
        return out
    }

    /// `case .night: Text(…)` → `Text(…)`.
    private static func dropCase(_ segment: [UInt8]) -> [UInt8] {
        let words = text(segment)
        for keyword in ["case", "default"] where words.hasPrefix(keyword) {
            let after = segment.count > keyword.count ? segment[keyword.count] : colon
            guard !isIdent(after), let c = segment.firstIndex(of: colon) else { continue }
            return trimmed(Array(segment[(c+1)...]))
        }
        return segment
    }

    // MARK: Masking

    /// Comments become spaces; string contents (interpolations too) become `x`, quotes kept, so `""` stays empty.
    static func mask(_ s: [UInt8]) -> [UInt8] {
        var out = s, i = 0
        func at(_ k: Int, _ c: UInt8) -> Bool { k < s.count && s[k] == c }
        while i < s.count {
            if at(i, slash), at(i+1, slash) {
                while i < s.count, s[i] != newline { out[i] = space; i += 1 }
            } else if at(i, slash), at(i+1, star) {
                var depth = 0
                while i < s.count {
                    if at(i, slash), at(i+1, star) { depth += 1; out[i] = space; out[i+1] = space; i += 2; continue }
                    if at(i, star), at(i+1, slash) { depth -= 1; out[i] = space; out[i+1] = space; i += 2; if depth == 0 { break }; continue }
                    if s[i] != newline { out[i] = space }
                    i += 1
                }
            } else if s[i] == quote {
                i = maskString(s, &out, i)
            } else {
                i += 1
            }
        }
        return out
    }

    /// Masks the string literal opening at `i` (single or triple quoted); returns the index after it.
    private static func maskString(_ s: [UInt8], _ out: inout [UInt8], _ start: Int) -> Int {
        let triple = start+2 < s.count && s[start+1] == quote && s[start+2] == quote
        let close = triple ? 3 : 1
        var i = start+close
        func closes(_ k: Int) -> Bool { (0..<close).allSatisfy { k+$0 < s.count && s[k+$0] == quote } }
        while i < s.count {
            if s[i] == backslash, i+1 < s.count, s[i+1] == UInt8(ascii: "(") {
                out[i] = masked; out[i+1] = masked; i += 2
                var depth = 1
                while i < s.count, depth > 0 {
                    if s[i] == quote {
                        let end = maskString(s, &out, i)
                        for k in i..<end { out[k] = masked }
                        i = end; continue
                    }
                    if s[i] == UInt8(ascii: "(") { depth += 1 } else if s[i] == UInt8(ascii: ")") { depth -= 1 }
                    if s[i] != newline { out[i] = masked }
                    i += 1
                }
                continue
            }
            if s[i] == backslash {
                out[i] = masked
                if i+1 < s.count { out[i+1] = masked }
                i += 2; continue
            }
            if closes(i) { return i+close }
            if s[i] != newline { out[i] = masked }
            i += 1
        }
        return i
    }

    // MARK: Bytes

    static func named(_ bytes: [UInt8]) -> Bool { naming.contains { find($0, in: bytes, from: 0) != nil } }
    static func find(_ needle: [UInt8], in hay: [UInt8], from start: Int) -> Int? {
        guard !needle.isEmpty, hay.count >= needle.count, start <= hay.count-needle.count else { return nil }
        for i in start...(hay.count-needle.count) where hay[i] == needle[0] && Array(hay[i..<(i+needle.count)]) == needle { return i }
        return nil
    }
    /// Just past the bracket that balances `m[i]`.
    static func match(_ m: [UInt8], _ i: Int) -> Int {
        guard let close = openers[m[i]] else { return i+1 }
        var depth = 0
        for j in i..<m.count {
            if m[j] == m[i] { depth += 1 } else if m[j] == close { depth -= 1; if depth == 0 { return j+1 } }
        }
        return m.count
    }
    static func skip(_ m: [UInt8], _ start: Int, newlines: Bool = true) -> Int {
        var i = start
        while i < m.count, m[i] == space || m[i] == tab || (newlines && (m[i] == newline || m[i] == ret)) { i += 1 }
        return i
    }
    static func trimmed(_ bytes: [UInt8]) -> [UInt8] {
        let blank: Set<UInt8> = [space, tab, newline, ret]
        guard let first = bytes.firstIndex(where: { !blank.contains($0) }), let last = bytes.lastIndex(where: { !blank.contains($0) }) else { return [] }
        return Array(bytes[first...last])
    }
    static func text(_ bytes: [UInt8], _ a: Int = 0, _ b: Int? = nil) -> String { String(decoding: bytes[a..<(b ?? bytes.count)], as: UTF8.self) }
    static func isIdentStart(_ b: UInt8) -> Bool { (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 }
    static func isIdent(_ b: UInt8) -> Bool { isIdentStart(b) || (b >= 48 && b <= 57) }
}
