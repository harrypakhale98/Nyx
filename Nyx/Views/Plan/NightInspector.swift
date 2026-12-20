import SwiftUI

/// The night's score breakdown in a trailing inspector, beside the month or the park's page in a
/// wide iPad window (`WideLayout.inspector`). Narrower windows and accessibility sizes keep the sheet.
/// `actions` adds what the screen offers for that night (Plan: open it, add it to Calendar). The screen's
/// own bar shows and hides it ("Hide the breakdown"): items in an inspector's bar are dropped in some splits.
struct NightInspector<Actions: View>: View {
    @Environment(\.nyx) private var palette
    let night: Night
    var isTonight=true
    /// The park's closure, under the score (`ScoreBreakdownView.closure`).
    var closure:String?=nil
    /// The park's danger alert, in its place where no closure stands.
    var danger:String?=nil
    @ViewBuilder var actions: Actions
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                ScoreBreakdownView(night:night,isTonight:isTonight,inline:true,closure:closure,danger:danger)
                actions
            }.padding(.horizontal,22).padding(.vertical,20)
        }
        .id(night.id).foregroundStyle(palette.ink)
        // Open to the night like the page beside it: void black, not an indigo box, parted from the
        // month or the park by one starlight hairline that thickens with Increase Contrast and Bold Text.
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment:.leading) { Rectangle().fill(palette.rule).frame(width:0.5*palette.stroke).ignoresSafeArea().accessibilityHidden(true) }
        .inspectorColumnWidth(min:320,ideal:380,max:440)
    }
}
extension NightInspector where Actions == EmptyView {
    init(night:Night,isTonight:Bool=true,closure:String?=nil) { self.init(night:night,isTonight:isTonight,closure:closure,actions:{ EmptyView() }) }
}
#Preview("Inspector") {
    let model=PlanModel()
    if let park=model.home {
        NavigationStack { Color.black.inspector(isPresented:.constant(true)) { NightInspector(night:model.night(park)) } }
            .environment(model).preferredColorScheme(.dark)
    }
}
#Preview("Inspector • AX3") {
    let model=PlanModel()
    if let park=model.home {
        NightInspector(night:model.night(park)) { Button("Open this night") {}.secondaryAction() }
            .environment(model).dynamicTypeSize(.accessibility3).preferredColorScheme(.dark)
    }
}
#Preview("Inspector • closure, night vision") {
    let model=PlanModel()
    if let park=model.home {
        NightInspector(night:model.night(park),closure:"Keys View Road closed at night") { Button("Open this night") {}.secondaryAction() }
            .environment(model).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
    }
}
