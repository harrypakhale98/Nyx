import SwiftUI

/// Where every distance in reach is measured from, one for Tonight and Plan: a chosen park, a city or
/// town, or the device location, one at a time, and the one radius (`PlanModel.radiusMeters`).
/// "From Joshua Tree · 200 mi ⌃" on the first line; how the distance is measured under it, with Near
/// me trailing that line in full words. Below other content it carries its own heading, so the
/// headings rotor finds it. The screen showing it presents the picker and the location explainer
/// (`StartingPointSheets`).
struct StartingPointPanel: View {
    @Environment(PlanModel.self) private var model
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo:.subheadline) private var dotSize=3.0
    var heading=false
    /// Off where the panel opens a column (Tonight's right column on a wide iPad).
    var rule=true
    /// On where the screen already asks "Where do you start from?" above (Tonight's first run), which
    /// says location is off itself and offers Near me: the panel then says and offers neither a second time.
    var askedAbove=false
    /// Opens the starting-point picker.
    let choose:()->Void
    /// Near me: the explainer first, or the location itself (`StartingPointSheets.nearMe`).
    let nearMe:()->Void
    private var location:LocationService { model.location }
    var body: some View {
        Panel(rule:rule) { VStack(alignment:.leading,spacing:0) {
            // Inside the panel, under its hairline, so it heads this row and not the section above;
            // with the row's own 44 pt height that leaves the 16 pt other panels keep under a heading.
            if heading { Eyebrow(text:"Starting point").padding(.bottom,4) }
            // One row: where from, how far, and Near me at the trailing edge; how it is measured under it.
            ViewThatFits(in:.horizontal) {
                VStack(alignment:.leading,spacing:0) {
                    // Read after how the radius is measured, which stands under it.
                    HStack(spacing:6) { origin(wraps:false); dot; radiusMenu; Spacer(minLength:8); locationControl.accessibilitySortPriority(-1) }
                    crowFlies(underName:true)
                }
                // A long name, or accessibility sizes: the name wraps and the radius goes underneath.
                VStack(alignment:.leading,spacing:4) {
                    origin(wraps:true)
                    // How it is measured stays right under the radius, above Near me where that has a line of its own.
                    ViewThatFits(in:.horizontal) {
                        VStack(alignment:.leading,spacing:0) { HStack(spacing:8) { radiusMenu; Spacer(minLength:8); locationControl.accessibilitySortPriority(-1) }; crowFlies(underName:false) }
                        VStack(alignment:.leading,spacing:8) { VStack(alignment:.leading,spacing:0) { radiusMenu; crowFlies(underName:false) }; locationControl }
                    }
                }
            }
            // Said until a place is chosen; after that the row above already names it.
            if !askedAbove, (location.denied && !model.startChosen) || DebugScenario.state=="no-location" { Text("Location is off. Choose your city or the park closest to you.").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true).padding(.top,8) }
            if let message=location.message { Text(message).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true).padding(.top,8) }
        }
        // The layouts settle on their first pass; a surrounding animation must not morph one into another.
        .transaction { $0.animation=nil }
        // One container, so the accessibility audit can find the row (`startingPoint`).
        .accessibilityElement(children:.contain).accessibilityIdentifier("startingPoint") }
    }
    /// Read on its own after the radius ("Radius, 200 mi", then "in a straight line"): visible text
    /// is never hidden from VoiceOver, which the accessibility audit checks wherever the panel shows. It keeps the starting point's icon column (the same symbol, hidden, at the same size), so its
    /// words start under "From", not under the pin; where the radius sits at
    /// the leading edge under a wrapped name (a long one, or accessibility sizes), it aligns with the radius instead.
    private func crowFlies(underName:Bool)->some View {
        Label {
            Text("in a straight line").font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal:false,vertical:true)
        } icon:{ if underName { Image(systemName:originSymbol).hidden().accessibilityHidden(true) } }
        .font(.subheadline)
    }
    /// The starting point's symbol: a pin for a park, a building for a city or town, the arrow for the device.
    private var originSymbol:String { location.latitude != nil ? "location.fill" : model.homePlace == nil ? "mappin.and.ellipse" : "building.2" }
    /// The separator between the starting point and its radius, drawn as a shape rather than a "·"
    /// glyph: a four-point character is mostly anti-aliasing, which the contrast audit measures as text.
    private var dot: some View { Circle().fill(palette.muted).frame(width:dotSize,height:dotSize).accessibilityHidden(true) }
    private func origin(wraps:Bool)->some View {
        Button { choose() } label:{
            // A chevron says the line is a choice, not a caption (after denying location, people looked for one).
            HStack(spacing:6) {
                Group {
                    if location.latitude==nil { Label(String(localized:"From \(model.homePlace?.label ?? model.originName)"),systemImage:originSymbol) }
                    else { Label("From your location",systemImage:originSymbol) }
                }.multilineTextAlignment(.leading).fixedSize(horizontal:!wraps,vertical:true)
                Image(systemName:"chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(palette.muted).accessibilityHidden(true)
            }
        }.font(.subheadline).frame(minHeight:44).contentShape(Rectangle()).accessibilityHint("Choose a city, town or park to start from")
    }
    /// Near me (or Settings when location is off), always in words: it is the main way into location.
    @ViewBuilder private var locationControl:some View {
        if location.locating { ProgressView().accessibilityLabel("Finding your location") }
        else if askedAbove { EmptyView() }
        else if location.denied { Button { if let url=URL(string:UIApplication.openSettingsURLString) { openURL(url) } } label:{ Label("Settings",systemImage:"location.slash").font(.subheadline).frame(minHeight:30) }.secondaryAction().fixedSize(horizontal:!typeSize.isAccessibilitySize,vertical:true).accessibilityLabel("Turn on location in Settings").accessibilityInputLabels([Text("Settings"),Text("Turn on location")]) }
        else if location.latitude==nil { Button { nearMe() } label:{ Label("Near me",systemImage:"location").font(.subheadline).frame(minHeight:30) }.secondaryAction().fixedSize(horizontal:!typeSize.isAccessibilitySize,vertical:true).accessibilityLabel("Use my location").accessibilityInputLabels([Text("Near me"),Text("Use my location")]) }
    }
    /// The radius as the distance itself in amber with the system's up-down chevrons; a menu of four
    /// distances in the locale's unit (`SearchRadius`), and the current one too when it was set in the
    /// other unit. A plain label, so "200 mi" sits on the row's text with no control inset of its own.
    private var radiusMenu:some View {
        @Bindable var model=model
        let distance=SearchRadius.label(model.radiusMeters)
        return Menu {
            Picker("Radius",selection:$model.radiusMeters) {
                ForEach(SearchRadius.choices(SearchRadius.steps(),keeping:model.radiusMeters),id:\.self) { meters in Text(SearchRadius.label(meters)).tag(meters) }
            }.pickerStyle(.inline)
        } label:{
            HStack(spacing:4) {
                Text(distance)
                Image(systemName:"chevron.up.chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.subheadline).foregroundStyle(palette.ink).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize(horizontal:!typeSize.isAccessibilitySize,vertical:true)
        .accessibilityLabel("Radius").accessibilityValue(distance).accessibilityInputLabels([Text("Radius"),Text("Distance")])
    }
}

/// The starting-point picker and the location explainer, for a screen that shows `StartingPointPanel`.
/// "Near me" chosen in the picker brings the explainer (or the location) once the picker has closed.
struct StartingPointSheets: ViewModifier {
    @Environment(PlanModel.self) private var model
    @Binding var choosing:Bool
    @Binding var explaining:Bool
    @State private var nearMeAfterPicker=false
    func body(content:Content)->some View {
        content
        .sheet(isPresented:$choosing,onDismiss:{ if nearMeAfterPicker { nearMeAfterPicker=false; Self.nearMe(model) { explaining=true } } }) {
            NavigationStack { StartingPointPicker(nearMe:{ nearMeAfterPicker=true },selectedParkID:model.homeID,selectedPlace:model.homePlace,locationOff:model.location.denied || DebugScenario.state=="no-location") { choice in
                switch choice {
                case .park(let id): model.choose(parkID:id)
                case .place(let place): model.choose(place)
                }
                model.location.clear()
            } }.nyxPresentation().presentationDetents([.large])
        }
        .sheet(isPresented:$explaining) { PermissionExplainer(symbol:"location",title:"Find dark places near you",message:"Nyx uses your location while you use it: to find parks within a straight-line distance, to start from where you are next time, to notice when you are at a U.S. national park, to turn the star map to true north and to turn night vision on at dusk. It stays on this iPhone. You can also choose a city or a park.",action:"Use my location") { explaining=false;model.location.request() }.nyxPresentation() }    }
    /// The explainer only before iOS's first prompt; once answered, Near me just finds you.
    static func nearMe(_ model:PlanModel,explain:()->Void) { if model.location.needsPermission { explain() } else { model.location.request() } }
}

#Preview("Starting point") { StartingPointPanel(choose:{},nearMe:{}).padding().background(.black).environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Starting point • Near me asked above") { StartingPointPanel(askedAbove:true,choose:{},nearMe:{}).padding().background(.black).environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Starting point • AX5") { ScrollView { StartingPointPanel(choose:{},nearMe:{}).padding() }.background(.black).environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
