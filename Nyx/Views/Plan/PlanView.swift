import SwiftUI

/// Plan: the one place for "when". It opens on the best nights in reach over the next 30 (where and
/// which night, this month); then one park's month (the calendar), or the best park in reach for each
/// night you are free (the trip planner). A segmented control floats under the bar, so each answer is
/// one tap from the others. The starting point and radius are Tonight's, one for the whole app.
struct PlanView: View {
    enum Mode: String, CaseIterable { case best, month, free }
    /// This window's commands, which carry its calendar requests.
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    /// In a short window (an iPhone in landscape) the picker stands in the navigation bar's own row, in the title's
    /// place, so the bars leave the nights the height. Not at accessibility sizes: the bar does not grow with the text.
    private var inBar:Bool { verticalSize == .compact && !typeSize.isAccessibilitySize }
    @Environment(\.nyx) private var palette
    /// Kept per window. A new key, so a window saved on the month before best nights existed opens on them.
    @SceneStorage("planView") private var mode:Mode = .best
    /// The mode a DEBUG route names (`-nyx-screen plan|calendar|best`, `-nyx-plan-trip`), chosen before the
    /// first frame so a capture or a test never starts another mode's work; cleared by the picker.
    @State private var forced:Mode? = Self.routed
    private static var routed:Mode? {
        if DebugScenario.isEnabled("plan-trip") { return .free }
        switch DebugScenario.screen { case "plan","calendar": return .month; case "best": return .best; default: return nil }
    }
    private var shown:Mode { forced ?? mode }
    /// The page's width, so the picker over the trip planner is as wide as the planner's page.
    @State private var width=0.0
    /// iPhone Duo's fold on its inner display (`readingFold`): the picker keeps to the leading half, off the crease.
    @State private var fold:Fold?
    var body: some View {
        Group {
            switch shown {
            // The picker lives inside the month, so the inspector's column stays clear of it.
            case .month: CalendarView(bar:inBar ? nil : AnyView(picker))
            case .best: BestNightsView()
            case .free: TripPlannerView()
            }
        }
        .safeAreaBar(edge:.top,spacing:0) { if shown != .month, !inBar { picker.readableColumn(WideLayout.pageWidth(width:width,largeText:typeSize.isAccessibilitySize)) } }
        .measuringWidth($width)
        .readingFold($fold)
        .navigationTitle("Plan").navigationBarTitleDisplayMode(.inline)
        .tabRootToolbar()
        .toolbar {
            if inBar { ToolbarItem(placement:.principal) { barPicker } }
            // Ask Nyx plans over the same nights, on this device; only where the model is available.
            if OnDeviceGuide.available {
                ToolbarItem(placement:.topBarTrailing) {
                    NavigationLink { GuideView(mode:.planning) } label:{ Label("Ask Nyx",systemImage:"sparkles") }
                        .accessibilityLabel("Ask Nyx").accessibilityInputLabels([Text("Ask Nyx"),Text("Ask")])
                }
            }
        }
        // A park dragged here (from Parks, Tonight or the map, or another window) opens its month.
        .acceptsPark("Plan this park",systemImage:"calendar") { park in
            commands?.calendarRequest=CalendarRequest(parkID:park.id,year:nil,month:nil)
        }
        // A `nyx://calendar` link lands on the month it names: now, or, where something
        // being written stands over Plan, once Plan's first screen is back (`CalendarRequest.waits`).
        .onChange(of:commands?.calendarRequest) { _,request in if let request, !request.waits { turnToMonth() } }
        .onAppear { if commands?.calendarRequest != nil { turnToMonth() } }
    }
    /// A DEBUG route is moved to the month, not cleared: the window's saved mode arrives a frame later, and the
    /// calendar would be made again without the month it had just been asked for.
    private func turnToMonth() {
        mode = .month
        if forced != nil { forced = .month }
    }
    private var control: some View {
        Picker("Plan",selection:Binding(get:{ shown },set:{ forced=nil; mode=$0 })) {
            Text("Best nights").tag(Mode.best)
            Text("One park").tag(Mode.month)
            Text("Nights I can go").tag(Mode.free)
        }
    }
    private static let hint:LocalizedStringKey="The best nights in reach this month, one park's month, or the best park for each night you are free."
    /// The same picker in the navigation bar (`inBar`): the bar is its own glass.
    private var barPicker: some View {
        ViewThatFits(in:.horizontal) {
            control.pickerStyle(.segmented).fixedSize(horizontal:true,vertical:false)
            Menu { control } label:{
                HStack(spacing:8) { Text(Self.name(shown)); Image(systemName:"chevron.up.chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true) }.foregroundStyle(palette.ink)
            }.accessibilityLabel("Plan").accessibilityValue(Text(Self.name(shown)))
        }.accessibilityHint(Self.hint)
    }
    /// Segmented where its three names fit; a menu otherwise (`FittingPicker`), which grows with the
    /// text instead of truncating ("My free nights" does not fit a third of a 375 pt phone at the
    /// largest standard sizes). Across iPhone Duo's fold, the leading half only: centred, the middle
    /// segment sat on the crease.
    private var picker: some View {
        // The menu's label on glass (a solid panel where glass would cost contrast), so the page that
        // scrolls under the bar is veiled behind it rather than running through the words. Starlight, as
        // every control that is not the score: amber is the score's and light's.
        let menu=Menu { control } label:{
            HStack(spacing:8) { Text(Self.name(shown)).multilineTextAlignment(.leading); Image(systemName:"chevron.up.chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true) }
                .foregroundStyle(palette.ink).padding(.horizontal,18).padding(.vertical,10)
                .nyxGlass(RoundedRectangle(cornerRadius:NyxMetrics.heroRadius,style:.continuous),role:.bar)
        }
        .accessibilityLabel("Plan").accessibilityValue(Text(Self.name(shown)))
        return FittingPicker {
            // On the same glass as the menu, so the page scrolling under the bar never runs through its names.
            // The segments have their own edge, so the solid panel behind them takes no outline but Increase Contrast's.
            control.pickerStyle(.segmented).padding(4).nyxGlass(Capsule(),role:.bar,holdsControls:true,outlined:false)
        } menu:{
            // A narrow phone at the largest sizes takes the menu a step smaller. Where even that is wider than
            // the bar (the longest name on a 375 pt phone at the largest size), its label wraps between words.
            ViewThatFits(in:.horizontal) { menu;menu.dynamicTypeSize(...DynamicTypeSize.accessibility3) }
        }
        .frame(maxWidth:fold.flatMap { $0.dividesWidth && $0.minX>300 ? $0.minX-48 : nil } ?? .infinity).frame(maxWidth:.infinity,alignment:.leading)
        // As wide as the page under it (the month's column, or the planner's), set by whoever places it.
        .padding(.horizontal,NyxMetrics.pagePadding).padding(.vertical,8)
        .accessibilityHint(Self.hint)
    }
    private static func name(_ mode:Mode)->LocalizedStringKey {
        switch mode { case .best: "Best nights"; case .month: "One park"; case .free: "Nights I can go" }
    }
}
#Preview("Plan") { NavigationStack { PlanView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Plan • short and wide",traits:.landscapeLeft) { NavigationStack { PlanView() }.environment(PlanModel()).preferredColorScheme(.dark) }
#Preview("Plan AX5") { NavigationStack { PlanView() }.environment(PlanModel()).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
