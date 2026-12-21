import SwiftUI
import Testing
@testable import Nyx

/// The score numeral's one weight (`ScoreNumeral.weight`), drawn as the iPhone draws it.
@Suite("The score numeral's weight") @MainActor struct NumeralWeightTests {
    private static let styles:[(Font.TextStyle,String)]=[(.largeTitle,"largeTitle"),(.title,"title"),(.title2,"title2"),(.title3,"title3")]
    private func image(_ view:some View,_ legibility:LegibilityWeight)->CGImage? {
        let renderer=ImageRenderer(content:view.foregroundStyle(.black).padding(8).background(.white).environment(\.legibilityWeight,legibility))
        renderer.scale=4
        return renderer.cgImage
    }
    private func pixels(_ image:CGImage?)->Data? { image?.dataProvider?.data as Data? }
    /// How dark the picture is in all: more for heavier strokes.
    private func ink(_ image:CGImage?)->Int {
        guard let image, let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0) else { return 0 }
        context.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        guard let data=context.data else { return 0 }
        return UnsafeRawBufferPointer(start:data,count:image.width*image.height).reduce(0) { $0+255-Int($1) }
    }
    private func numeral(_ style:Font.TextStyle,_ weight:Font.Weight)->some View { Text("64").font(.system(style,design:.serif).weight(weight)) }

    @Test("Regular draws what light drew, and Bold Text makes it heavier") func weight() throws {
        for (style,name) in Self.styles {
            let light=try #require(pixels(image(numeral(style,.light),.regular))), now=image(numeral(style,ScoreNumeral.weight),.regular)
            #expect(pixels(now) == light,"\(name) changed with Bold Text off")
            let bold=ink(image(numeral(style,ScoreNumeral.weight),.bold)), plain=ink(now)
            #expect(plain>0 && Double(bold)>Double(plain)*1.05,"\(name) is no heavier under Bold Text: \(plain), \(bold)")
        }
    }
    /// The river's loupe is a 56-point circle: its widest score stays inside it where the numeral's foot is.
    @Test("The widest score fits the time river's loupe under Bold Text") func loupe() throws {
        let image=try #require(image(Text(100,format:.number).scoreNumeral(size:22,accent:.black),.bold))
        let width=Double(image.width)/4-16, chord=2*(28.0*28-18*18).squareRoot()
        #expect(width<chord,"\(width) of \(chord) points")
    }
}
