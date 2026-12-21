import XCTest

/// The night vision switch in the bar is the way out of night vision, and its glyph is all it draws. In each palette, on
/// and off, the flashlight inside must stand at 3:1 or more from what surrounds it, for typical and for protan eyes,
/// measured in the screen's own pixels (the filter is applied there): the brighter red and Nyx's Increase Contrast
/// palette included.
@MainActor final class NightVisionSwitchUITests: XCTestCase {
    private let app=XCUIApplication()
    override func setUp() { continueAfterFailure=true }

    func testTheSwitchsGlyphStandsOutOnAndOff() throws {
        for extra in [[],["-nyx-contrast"],["-nyx-brighter-red"],["-nyx-brighter-red","-nyx-contrast"]] {
            app.launchArguments=["-nyx-red-off","-nyx-reduce-motion","-nyx-screen","tonight"]+extra
            app.launch()
            let name=extra.isEmpty ? "normal" : extra.map { $0.replacingOccurrences(of:"-nyx-",with:"") }.joined(separator:"+")
            let toggle=app.buttons.matching(NSPredicate(format:"label == %@","Night vision")).firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout:30),"No night vision switch")
            try measure(toggle,"\(name)-off")
            toggle.tap()
            // Reduce Motion: the palette crossfades at once; the wait covers the fade.
            _=app.wait(for:.runningForeground,timeout:1); Thread.sleep(forTimeInterval:2)
            try measure(toggle,"\(name)-on")
            toggle.tap()
        }
    }

    /// The flashlight against its surround, in the middle of the switch, where the glyph is and the ring is not.
    private func measure(_ toggle:XCUIElement,_ name:String) throws {
        let shot=XCUIScreen.main.screenshot().image, frame=toggle.frame
        let scale=shot.scale, side=Int(min(frame.width,frame.height)*scale)
        let width=Int(frame.width*scale), height=Int(frame.height*scale)
        var bytes=[UInt8](repeating:0,count:width*height*4)
        let context=try XCTUnwrap(CGContext(data:&bytes,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        UIGraphicsPushContext(context)
        context.translateBy(x:0,y:CGFloat(height)); context.scaleBy(x:1,y:-1)
        shot.draw(in:CGRect(x:-frame.minX*scale,y:-frame.minY*scale,width:shot.size.width*scale,height:shot.size.height*scale))
        UIGraphicsPopContext()
        if let image=context.makeImage() {
            let zoom=XCTAttachment(image:UIImage(cgImage:image)); zoom.name="switch-\(name)"; zoom.lifetime = .keepAlways; add(zoom)
        }
        // The middle half of the glyph's circle.
        let half=side/4, cx=width/2, cy=height/2
        var pixels:[(Double,Double,Double)]=[]
        for y in (cy-half)..<(cy+half) { for x in (cx-half)..<(cx+half) {
            let i=(y*width+x)*4
            pixels.append((Double(bytes[i]),Double(bytes[i+1]),Double(bytes[i+2])))
        } }
        for (eyes,see) in [("typical",Self.typical),("protan",Self.protan)] {
            let lums=pixels.map(see).sorted()
            let dark=lums[lums.count/10], light=lums[lums.count*9/10]
            let ratio=(light+0.05)/(dark+0.05)
            print("SWITCH \(name) \(eyes) \(String(format:"%.2f",ratio))")
            XCTAssertGreaterThanOrEqual(ratio,3,"\(name), \(eyes) eyes: the flashlight stands at \(String(format:"%.2f",ratio)):1")
        }
    }
    private static func linear(_ v:Double)->Double { let c=v/255; return c<=0.04045 ? c/12.92 : pow((c+0.055)/1.055,2.4) }
    private static func typical(_ p:(Double,Double,Double))->Double { 0.2126*linear(p.0)+0.7152*linear(p.1)+0.0722*linear(p.2) }
    /// Protanopia (Machado, Oliveira and Fernandes 2009, severity 1), on linear light.
    private static func protan(_ p:(Double,Double,Double))->Double {
        let r=linear(p.0), g=linear(p.1), b=linear(p.2)
        let rr=max(0,0.152286*r+1.052583*g-0.204868*b), gg=max(0,0.114503*r+0.786281*g+0.099216*b), bb=max(0,-0.003882*r-0.048116*g+1.051998*b)
        return 0.2126*rr+0.7152*gg+0.0722*bb
    }
}
