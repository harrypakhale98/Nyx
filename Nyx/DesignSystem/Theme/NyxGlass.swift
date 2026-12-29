import SwiftUI

/// Liquid Glass for what floats over the sky, one rule everywhere: the system's glass normally, and
/// a solid panel with the card hairline (`line` at half the palette's stroke) wherever glass would cost
/// contrast: Reduce Transparency, Increase Contrast and night vision (`solid`). Each role keeps its tint.
struct NyxGlass<S: Shape>: ViewModifier {
    enum Role {
        /// A floating control (the sky's buttons and panels): glass lightly darkened.
        case control
        /// The park pill, its list and the Ask Nyx bar: darkened more, so a name keeps its contrast over a
        /// bright stretch of the Milky Way, and interactive, so it answers the finger (but see `holdsControls`).
        case pill
        /// A control in a bar the page scrolls under (Plan's mode menu at large text sizes): tinted nearly
        /// solid, so the words passing beneath are veiled rather than read through the glass.
        case bar
    }
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    private var reduceTransparency: Bool { access.reduceTransparency }
    let shape: S
    let role: Role
    /// The glass stands behind controls of its own (Plan's segments, the Ask Nyx bar, the open list of parks)
    /// rather than being one button's label. It is then never interactive: interactive glass takes the touch
    /// itself, and on iOS 27.3 the segments behind it answered no tap, press or drag.
    var holdsControls=false
    /// Off where what stands on the solid panel already has an edge of its own (Plan's segments), so it is not
    /// outlined twice; Increase Contrast draws the hairline all the same.
    var outlined=true
    /// A pill's glass id, so the list grows out of the pill (`glassEffectID`).
    var id: String?=nil
    var namespace: Namespace.ID?=nil
    /// Where glass gives way to a solid panel.
    static func solid(_ palette: NyxPalette, reduceTransparency: Bool) -> Bool { reduceTransparency || palette.nightVision || palette.highContrast }
    @ViewBuilder func body(content: Content) -> some View {
        if Self.solid(palette,reduceTransparency:reduceTransparency) {
            content.background(shape.fill(palette.panel)).overlay { if outlined || palette.highContrast { shape.stroke(palette.line,lineWidth:0.5*palette.stroke) } }
        } else if let id, let namespace {
            content.glassEffect(glass,in:shape).glassEffectID(id,in:namespace).glassEffectTransition(.matchedGeometry)
        } else {
            content.glassEffect(glass,in:shape)
        }
    }
    /// Tinted black, neutral as the system's own glass in the bars beside it, not the panel's indigo. Only the
    /// standard palette reaches here: night vision and Increase Contrast are solid (`solid`).
    private var glass: Glass {
        switch role {
        case .control: .regular.tint(Color.black.opacity(0.35))
        case .pill: .regular.tint(Color.black.opacity(0.5)).interactive(!holdsControls)
        case .bar: .regular.tint(Color.black.opacity(0.85)).interactive(!holdsControls)
        }
    }
}
extension View {
    /// `NyxGlass`: system glass, or a solid panel where glass would cost contrast.
    /// `holdsControls` where the glass stands behind controls instead of being a button's label.
    func nyxGlass<S: Shape>(_ shape: S, role: NyxGlass<S>.Role = .control, holdsControls: Bool=false, outlined: Bool=true, id: String?=nil, in namespace: Namespace.ID?=nil) -> some View {
        modifier(NyxGlass(shape:shape,role:role,holdsControls:holdsControls,outlined:outlined,id:id,namespace:namespace))
    }
}

/// A choice among a few, segmented where its segments fit the width and a native menu where they do
/// not (a long place name, a narrow column, large text), decided by the layout rather than by a guess
/// or a hidden copy measured on the side. Always the menu at accessibility sizes, whose label wraps.
struct FittingPicker<Segmented: View, Menu: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let segmented: Segmented
    @ViewBuilder let menu: Menu
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize { menu }
            else { ViewThatFits(in:.horizontal) { segmented; menu } }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

#Preview("Glass • control and pill") {
    VStack(spacing:20) {
        Label("Facing south",systemImage:"location.north.line").padding(14).nyxGlass(RoundedRectangle(cornerRadius:NyxMetrics.controlRadius))
        Text(verbatim:"Joshua Tree").padding(.horizontal,18).padding(.vertical,10).nyxGlass(Capsule(),role:.pill)
    }.padding(30).background(NyxPalette.indigo).preferredColorScheme(.dark)
}
#Preview("Glass • solid (Increase Contrast)") {
    VStack(spacing:20) {
        Label("Facing south",systemImage:"location.north.line").padding(14).nyxGlass(RoundedRectangle(cornerRadius:NyxMetrics.controlRadius))
        Text(verbatim:"Joshua Tree").padding(.horizontal,18).padding(.vertical,10).nyxGlass(Capsule(),role:.pill)
    }.padding(30).background(NyxPalette.indigo).environment(\.nyx,NyxPalette(nightVision:false,highContrast:true)).preferredColorScheme(.dark)
}
/// The segments answer a tap: the glass behind them is not interactive (`holdsControls`).
#Preview("Glass • behind controls") {
    @Previewable @State var choice=0
    Picker("Plan",selection:$choice) { Text(verbatim:"Best nights").tag(0); Text(verbatim:"One park").tag(1) }.pickerStyle(.segmented)
        .padding(4).nyxGlass(Capsule(),role:.bar,holdsControls:true).padding(30).background(NyxPalette.indigo).preferredColorScheme(.dark)
}
private struct FittingPreview: View {
    @State private var choice=0
    var body: some View {
        FittingPicker {
            Picker("Sky drawn",selection:$choice) { Text(verbatim:"Here · Class 3").tag(0); Text(verbatim:"City · Class 8").tag(1) }.pickerStyle(.segmented)
        } menu:{
            Menu { Picker("Sky drawn",selection:$choice) { Text(verbatim:"Here (Class 3, estimated)").tag(0); Text(verbatim:"From a city (Class 8)").tag(1) } } label:{ Text(verbatim:choice == 0 ? "Here (Class 3, estimated)" : "From a city (Class 8)") }
        }.padding().background(.black).preferredColorScheme(.dark)
    }
}
#Preview("Fitting picker") { FittingPreview() }
#Preview("Fitting picker • narrow") { FittingPreview().frame(width:200) }
#Preview("Fitting picker • AX5") { FittingPreview().dynamicTypeSize(.accessibility5) }
