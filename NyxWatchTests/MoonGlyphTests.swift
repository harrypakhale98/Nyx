import SwiftUI
import Testing
import WidgetKit
@testable import NyxWatch

/// The small Moon's bright part is its lit part, in all eight phases, north and south, however the host
/// draws it: judged from the pixels, never from a symbol's name. The system's phase symbols trade
/// light for dark with the appearance, and on the watch a waxing Moon was once drawn lit on the left.
@MainActor @Suite struct MoonGlyphTests {
    static let phases: [Double] = [0, 0.10, 0.25, 0.40, 0.50, 0.60, 0.75, 0.90]
    static let modes: [WidgetRenderingMode] = [.fullColor, .accented, .vibrant]

    /// How strongly the picture is inked along the disc's middle: just inside its left and right limbs, and
    /// at its centre. Opacity is what every rendering mode keeps; the ink here is one light colour.
    struct Ink { let left: Double, centre: Double, right: Double }
    static func ink(_ view: some View, scheme: ColorScheme = .dark, mode: WidgetRenderingMode = .fullColor) throws -> Ink {
        let renderer = ImageRenderer(content: view.font(.system(size: 100)).foregroundStyle(.white).environment(\.colorScheme, scheme).environment(\.widgetRenderingMode, mode))
        renderer.scale = 2
        let image = try #require(renderer.cgImage), width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width*height*4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width*4,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func alpha(_ x: Int, _ y: Int) -> Double { Double(pixels[(y*width+x)*4+3])/255 }
        let columns = (0..<width).filter { x in (0..<height).contains { alpha(x, $0) > 0.1 } }, rows = (0..<height).filter { y in (0..<width).contains { alpha($0, y) > 0.1 } }
        let minX = try #require(columns.first), maxX = try #require(columns.last), minY = try #require(rows.first), maxY = try #require(rows.last)
        let radius = Double(maxX-minX)/2, middle = Double(maxX+minX)/2, y = (maxY+minY)/2
        func mean(_ band: ClosedRange<Double>) -> Double {
            let xs = stride(from: middle+band.lowerBound*radius, through: middle+band.upperBound*radius, by: 1).map { alpha(Int($0.rounded()), y) }
            return xs.reduce(0, +)/Double(max(1, xs.count))
        }
        return Ink(left: mean(-0.9 ... -0.6), centre: mean(-0.1...0.1), right: mean(0.6...0.9))
    }
    /// The lit side is the bright one, and the centre is lit only where more than half the disc is.
    static func expectLit(_ ink: Ink, fraction: Double, southern: Bool, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let name = Comment(rawValue: "\(what), phase \(fraction), \(southern ? "south" : "north"): \(ink)")
        switch fraction {
        case 0: #expect(ink.left < 0.5 && ink.centre < 0.5 && ink.right < 0.5, name, sourceLocation: sourceLocation)
        case 0.5: #expect(ink.left > 0.9 && ink.centre > 0.9 && ink.right > 0.9, name, sourceLocation: sourceLocation)
        default:
            let litRight = (fraction < 0.5) != southern
            #expect((litRight ? ink.right-ink.left : ink.left-ink.right) > 0.1, name, sourceLocation: sourceLocation)
            if fraction != 0.25, fraction != 0.75 { #expect((ink.centre > 0.5) == (fraction > 0.25 && fraction < 0.75), name, sourceLocation: sourceLocation) }
        }
    }

    /// How strongly a small Moon is inked at its left and right limbs: the outer fifth of its radius, over the middle rows.
    static func limbs(_ image: CGImage) throws -> (left: Double, right: Double) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width*height*4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width*4,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func alpha(_ x: Int, _ y: Int) -> Double { Double(pixels[(y*width+x)*4+3])/255 }
        let inked = (0..<width*height).filter { pixels[$0*4+3] > 20 }
        let left = try #require(inked.map { $0 % width }.min()), right = try #require(inked.map { $0 % width }.max())
        let top = try #require(inked.map { $0/width }.min()), bottom = try #require(inked.map { $0/width }.max())
        let band = max(1, (right-left+1)/10), middle = (top+bottom)/2, rows = middle-(bottom-top)/8...middle+(bottom-top)/8
        func mean(_ columns: ClosedRange<Int>) -> Double { rows.flatMap { y in columns.map { alpha($0, y) } }.reduce(0, +)/Double(rows.count*columns.count) }
        return (mean(left...left+band), mean(right-band...right))
    }
    /// A thin crescent at caption size still shows its lit side: the rim alone, all round, is weaker than light.
    @Test func aThinCrescentStandsOutFromTheRim() throws {
        for (lit, least) in [(0.03, 0.04), (0.06, 0.15), (0.12, 0.3)] {
            for (waning, southern) in [(false, false), (false, true), (true, false), (true, true)] {
                for scale in [2.0, 3] {
                    let fraction = acos(1-2*lit)/(2 * .pi), phase = MoonPhase(fraction: waning ? 1-fraction : fraction)
                    let renderer = ImageRenderer(content: MoonGlyph(phase: phase, southern: southern).font(.system(size: 12)).foregroundStyle(.white))
                    renderer.scale = scale
                    let image = try #require(renderer.cgImage), (left, right) = try Self.limbs(image)
                    let litRight = waning == southern
                    #expect((litRight ? right-left : left-right) > least, "\(lit) lit, waning \(waning), south \(southern), \(scale)x: \(left) \(right)")
                }
            }
        }
    }
    @Test func theDrawnMoonIsBrightWhereItIsLit() throws {
        for mode in Self.modes {
            for scheme in [ColorScheme.light, .dark] {
                for southern in [false, true] {
                    for fraction in Self.phases {
                        let ink = try Self.ink(MoonGlyph(phase: MoonPhase(fraction: fraction), southern: southern), scheme: scheme, mode: mode)
                        Self.expectLit(ink, fraction: fraction, southern: southern, "\(mode), \(scheme)")
                    }
                }
            }
        }
    }
    /// Inside a line of text only a symbol can stand (the inline faces).
    @Test func theSymbolInTextIsBrightWhereItIsLit() throws {
        for southern in [false, true] {
            for fraction in Self.phases {
                let mark = Image(systemName: MoonPhase(fraction: fraction).symbolName(southern: southern))
                Self.expectLit(try Self.ink(Text("\(mark)")), fraction: fraction, southern: southern, "in text")
            }
        }
    }
    /// The Moon's corner face as it ships, whose whole content is the Moon.
    @Test func theMoonFaceIsBrightWhereItIsLit() throws {
        for (id, southern) in [("jotr", false), ("npsa", true)] {
            let park = try watchPark(id)
            // Four weeks from the new Moon of 2026-12-09, a night at a time.
            for day in 0..<28 {
                let date = try instant("2026-12-09T06:00:00Z").addingTimeInterval(Double(day)*86400)
                let moon = MoonNow(at: date, park: park, night: park.currentNight(at: date)), phase = moon.phase
                // Clear of new, full and the very thin, where neither limb is the brighter by much.
                guard (10...90).contains(phase.percentLit) else { continue }
                let ink = try Self.ink(MoonComplicationView(previewFamily: .accessoryCorner, entry: MoonEntry(date: date, park: park, moon: moon, nightVision: false)))
                #expect(((ink.right > ink.left) == (phase.waxing != southern)), "\(id), day \(day), \(phase.name): \(ink)")
            }
        }
    }
}
