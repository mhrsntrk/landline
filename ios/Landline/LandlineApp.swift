import SwiftUI

@main
struct LandlineApp: App {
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
                .onChange(of: scenePhase) { _, phase in
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                    if phase == .active { Task { await purchases.refresh() } }
                }
        }
    }
}
