import SwiftUI
import SwiftData
import Combine
import StoreKit
import UserNotifications

/// Asks for an App Store rating once per version, only after a good moment: a night kept in the
/// journal, a night from field mode kept the morning after, or the third time an Excellent or
/// Pristine night is opened in this version. Never in field mode or night vision, where a bright
/// system sheet would cost the eyes their adaptation. iOS decides whether the prompt actually
/// appears (and limits it on its own); Nyx never fakes one. Every counter belongs to one version,
/// so 1.3 asks again on its own good moments rather than never.
@MainActor enum ReviewPrompt {
    static let askedKey="reviewAskedVersion"
    /// A beat after the moment, so the prompt never lands on a closing sheet.
    static let momentDelay=1.5
    /// Longer after a journal entry: the new star arrives 0.35 s after the editor drops and settles
    /// over 1.6 s (`StarArrival`), and the prompt must not land on the moment it follows.
    static let journalDelay=2.6
    /// Great nights opened, counted per version ("reviewGreatNights-1.2").
    static func greatNightsKey(version:String)->String { "reviewGreatNights-\(version)" }
    /// The version this build would ask for.
    static var version:String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "" }
    /// A night was opened; Excellent (75) or better counts toward this version's third.
    static func noteNightViewed(score:Int,defaults:UserDefaults = .standard,version:String=ReviewPrompt.version,ask:@MainActor (UserDefaults)->Void={ request(defaults:$0) }) {
        guard score>=ScoreBand.excellent.minimum else { return }
        let key=greatNightsKey(version:version)
        let count=defaults.integer(forKey:key)+1
        defaults.set(count,forKey:key)
        if count==3 { ask(defaults) }
    }
    /// The journal grew by one entry (not a store loading or an import of many), from its third on: a
    /// first night saved on the first evening is too soon to ask about the app. Asks when this version
    /// has not asked yet; `request` keeps the once-per-version rule.
    static func noteJournalEntry(old:Int,new:Int,defaults:UserDefaults = .standard,ask:@MainActor (UserDefaults)->Void={ request(defaults:$0,delay:journalDelay) }) {
        guard isJournalMoment(old:old,new:new), new>=3 else { return }
        ask(defaults)
    }
    nonisolated static func isJournalMoment(old:Int,new:Int)->Bool { new==old+1 }
    /// "Keep this night" saved: at dawn in field mode or on the park's page the morning after. The
    /// save also grows the journal by one, so while the tabs are alive `MomentsWatcher` reaches the
    /// same `request` and the second call finds the version claimed. This path is kept for a park
    /// opened in its own iPad window, where no watcher runs. At dawn inside field mode both are
    /// refused (`inField`), and nothing is recorded, so a later moment can still ask.
    static func noteFieldNightKept(defaults:UserDefaults = .standard,ask:@MainActor (UserDefaults)->Void={ request(defaults:$0) }) { ask(defaults) }
    /// Pure: whether to ask now. Once per version, never in the dark.
    nonisolated static func shouldAsk(askedVersion:String?,version:String,nightVision:Bool,inField:Bool)->Bool {
        !version.isEmpty && askedVersion != version && !nightVision && !inField
    }
    /// Records the ask for this version when `shouldAsk` allows it; false leaves nothing recorded.
    static func claim(defaults:UserDefaults,version:String,nightVision:Bool,inField:Bool)->Bool {
        guard shouldAsk(askedVersion:defaults.string(forKey:askedKey),version:version,nightVision:nightVision,inField:inField) else { return false }
        defaults.set(version,forKey:askedKey)
        return true
    }
    /// Whether field mode is anywhere in a presentation chain, not only on top: its own sheets
    /// (the "Keep this night" editor at dawn) are presented above it.
    static func inField(_ chain:[UIViewController])->Bool { chain.contains { $0 is FieldHostingController } }
    /// Every controller presented in the scene's windows, each window's root first.
    static func presented(in scene:UIWindowScene)->[UIViewController] {
        scene.windows.flatMap { window in
            var chain:[UIViewController]=[], next=window.rootViewController
            while let controller=next { chain.append(controller); next=controller.presentedViewController }
            return chain
        }
    }
    static func request(defaults:UserDefaults,delay:Double=momentDelay) {
        let previous=defaults.string(forKey:askedKey)
        guard DebugScenario.screen == nil,
              let scene=UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where:{ $0.activationState == .foregroundActive }),
              claim(defaults:defaults,version:version,nightVision:SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey),inField:inField(presented(in:scene))) else { return }
        // A beat after the moment itself, so the prompt never lands on top of a closing sheet.
        Task {
            try? await Task.sleep(for:.seconds(delay))
            // Night vision or field mode may have come on during the beat: no prompt, and the
            // version is left free to ask at a later moment.
            guard !SharedSettings.defaults.bool(forKey:NightLook.nightVisionKey), !inField(presented(in:scene)) else {
                defaults.set(previous,forKey:askedKey); return
            }
            AppStore.requestReview(in:scene)
        }
    }
}

/// Watches for the moments that lead somewhere: the first park saved offers promising-night
/// reminders (once, and only while iOS has not yet been asked), and a new journal entry may
/// ask for a rating. Invisible; lives behind the tabs.
struct MomentsWatcher: View {
    @Environment(PlanModel.self) private var model
    @Environment(SceneCommands.self) private var commands: SceneCommands?
    @Environment(\.nyx) private var palette
    @Environment(\.modelContext) private var context
    @Query private var saved:[SavedPark]
    /// The journal's entries by identifier only, read again after every save. Never the entries
    /// themselves: a query of them all would keep every one in memory behind the tabs for as long
    /// as Nyx runs (each once held its card's thumbnail too, before those moved out, `JournalCover`).
    @State private var journal:Set<PersistentIdentifier>?
    @AppStorage("notificationsEnabled") private var notificationsEnabled=false
    @AppStorage("reminderOfferShown") private var offerShown=false
    @State private var offering=false
    /// One offer for the whole app: every main window's watcher sees the same save.
    private static var claimed=false
    var body: some View {
        Color.clear.frame(width:0,height:0).accessibilityHidden(true)
            .onChange(of:saved.count) { old,new in
                // A park saved just now (not a store loading), by someone never asked about reminders.
                // Offered in the window the person is using, and only for a place that can get one: a park that
                // closes at night leaves the one offer for the next place.
                guard new>old, DebugScenario.screen == nil, !offerShown, !notificationsEnabled, !Self.claimed,
                      commands?.windowScene.map({ $0.activationState == .foregroundActive }) ?? true,
                      Self.offers(forSaved:saved.filter { Date.now.timeIntervalSince($0.savedAt)<30 }.map { model.park($0.parkID) }) else { return }
                Self.claimed=true
                Task {
                    guard await Self.undecided() else { Self.claimed=false; return }
                    offerShown=true
                    offer()
                }
            }
            .onAppear { readJournal() }
            // Any context's save, heard on the main thread.
            .onReceive(NotificationCenter.default.publisher(for:ModelContext.didSave).receive(on:DispatchQueue.main)) { _ in readJournal() }
            .sheet(isPresented:$offering) { explainer.nyxPresentation() }
    }
    /// After a save: a journal grown by one may ask for a rating, and its night waits to arrive as a
    /// star, so one recorded while the Journal is not in view arrives on the next visit. The new
    /// entry alone is read, in a context of its own that lets it go.
    private func readJournal() {
        guard let ids=try? context.fetchIdentifiers(FetchDescriptor<JournalEntry>()) else { return }
        let now=Set(ids)
        guard let old=journal else { journal=now; return }
        guard now != old else { return }
        journal=now
        ReviewPrompt.noteJournalEntry(old:old.count,new:now.count)
        let added=now.subtracting(old)
        guard ReviewPrompt.isJournalMoment(old:old.count,new:now.count), added.count==1, let id=added.first,
              let entryID=JournalEntry.id(of:id,in:context.container) else { return }
        ConstellationArrivals.expect(entryID.uuidString)
    }
    /// Whether places just saved call for the reminders offer (nil: one not read yet, which closes nowhere we know of).
    nonisolated static func offers(forSaved places:[Place?])->Bool { places.contains { $0.map(NotificationScheduler.canRemind) ?? true } }
    private var explainer:some View { RemindersExplainer { granted in notificationsEnabled=granted } }
    /// iOS has not yet asked about notifications.
    nonisolated private static func undecided() async -> Bool { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined }
    /// At once, over whatever is open (a park's page in a sheet, say). A tip's popover gives way first:
    /// a sheet asked of a window already showing one waited until some later presentation (a widget's
    /// tap) and arrived out of place.
    /// Once no page is opening or closing (the sheet a spot was just saved in, say), as a link is (`LinkQueue`).
    private func offer() {
        guard let commands else { offering=true; return }
        commands.links.add { await commands.links.settled(); showExplainer(over:commands.topController) }
    }
    private func showExplainer(over top:UIViewController?) {
        guard let top else { offering=true; return }
        let host=UIHostingController(rootView:explainer.nyxPresentation().environment(\.nyx,palette))
        // Three quarters, as the explainer asks of a SwiftUI sheet (`PermissionExplainer`); the whole
        // screen at accessibility sizes, where its choices follow the reason down the page.
        host.sheetPresentationController?.detents=top.traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? [.large()] : [.custom { $0.maximumDetentValue*0.75 },.large()]
        if top.modalPresentationStyle == .popover, let below=top.presentingViewController {
            top.dismiss(animated:true) { below.present(host,animated:true) }
        } else { top.present(host,animated:true) }
    }
}
