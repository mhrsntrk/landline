import SwiftUI

@main
struct LandlineApp: App {
    @UIApplicationDelegateAdaptor(NoticeDelegate.self) private var noticeDelegate
    @State private var hostStore = HostStore()
    /// App-wide settings, alongside the host list. The key bar's layout is one
    /// arrangement for every machine, so it cannot live on a `Host`.
    @State private var settingsStore = SettingsStore()
    @State private var purchases: Purchases = {
        #if DEBUG
        if let demo = DemoPurchaseClient() {
            return Purchases(access: LandlineAccess(), client: demo, free: demo.free)
        }
        #endif
        return Purchases(access: LandlineAccess())
    }()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        // UI tests: start as a first launch, whatever an earlier test saved.
        guard ProcessInfo.processInfo.environment["LANDLINE_DEMO_FRESH"] == "1" else { return }
        for host in hostStore.hosts { hostStore.delete(host) }
        for key in [SetupStep.key, SetupStep.addressKey] { UserDefaults.standard.removeObject(forKey: key) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            // `RootView` picks the stack or the split by horizontal size class.
            // The stores are attached above it so neither shape re-creates them.
            RootView()
                .environment(hostStore)
                .environment(settingsStore)
                .environment(purchases)
                // Files fetched out of a host's outbox land in `tmp` and were
                // never cleaned. What a machine pushes is often the sensitive
                // end of what it holds, so they do not get to sit there until
                // iOS feels like reclaiming the space.
                .task {
                    HostAPI.sweepFetchedOffers()
                    LandlineShortcuts.updateAppShortcutParameters()
                    // Test cases create their own StoreKit sessions and listeners.
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                    purchases.start()
                    await purchases.reload()
                }
                // The guide's reminder is for a setup that has not finished.
                .onChange(of: hostStore.hosts.isEmpty, initial: true) { _, empty in
                    if !empty { SetupReminder.cancel() }
                }
                .onChange(of: hostStore.hosts, initial: true) { _, hosts in QuickActions.update(hosts) }
                .task {
                    // Once per launch, and never over a quick action or a link.
                    if IntentRouter.shared.pendingHostID == nil, IntentRouter.shared.pendingLink == nil,
                       let id = QuickActions.lastOpened(hostStore.hosts) {
                        IntentRouter.shared.pendingHostID = id
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        AttentionNotices.scheduleNextCheck()
                        QuickActions.update(hostStore.hosts)
                    }
                    #if DEBUG
                    // Stands in for iOS granting a background refresh, which a
                    // simulator never does by itself:
                    // `LANDLINE_DEMO_NOTICE_CHECK=<seconds>` runs the same check
                    // that long after the app leaves the screen.
                    if phase == .background,
                       let delay = ProcessInfo.processInfo.environment["LANDLINE_DEMO_NOTICE_CHECK"].flatMap(Double.init) {
                        let task = UIApplication.shared.beginBackgroundTask()
                        Task {
                            try? await Task.sleep(for: .seconds(delay))
                            await AttentionNotices.check()
                            UIApplication.shared.endBackgroundTask(task)
                        }
                    }
                    #endif
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                    if phase == .active { Task { await purchases.refresh() } }
                }
        }
        .backgroundTask(.appRefresh(AttentionNotices.taskID)) {
            await AttentionNotices.check()
        }
    }
}
