import UIKit

// The machines on the app icon's long-press menu, most recently opened first.
// A tap goes through `IntentRouter`, the path a Shortcut takes, so Face ID and
// the purchase gate apply exactly as they do to a tap in the list.

enum QuickActions {
    static let type = "com.landlineclient.app.open-host"
    static let hostIDKey = "hostID"
    /// iOS shows four of the app's own items.
    static let limit = 4
    static let openLastKey = "openLastOnLaunch"

    /// Most recently opened first, then the list's own order.
    static func ranked(_ hosts: [Host], facts: [UUID: HostFact]) -> [Host] {
        let order = Dictionary(uniqueKeysWithValues: hosts.enumerated().map { ($1.id, $0) })
        return hosts.sorted { a, b in
            let x = facts[a.id]?.lastOpened, y = facts[b.id]?.lastOpened
            if x != y { return (x ?? .distantPast) > (y ?? .distantPast) }
            return order[a.id]! < order[b.id]!
        }
    }

    @MainActor static func update(_ hosts: [Host]) {
        UIApplication.shared.shortcutItems = ranked(hosts, facts: HostFacts.all()).prefix(limit).map { host in
            UIApplicationShortcutItem(
                type: type, localizedTitle: host.displayName, localizedSubtitle: host.hostname,
                icon: UIApplicationShortcutIcon(systemImageName: "terminal"),
                userInfo: [hostIDKey: host.id.uuidString as NSString])
        }
    }

    /// The host a quick action names, if it is one of these.
    static func hostID(_ item: UIApplicationShortcutItem) -> UUID? {
        guard item.type == type, let raw = item.userInfo?[hostIDKey] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    /// Cold launch: the machine last opened, when the setting asks for it.
    static func lastOpened(_ hosts: [Host], defaults: UserDefaults = .standard) -> UUID? {
        guard defaults.bool(forKey: openLastKey) else { return nil }
        let facts = HostFacts.all(defaults)
        return ranked(hosts, facts: facts).first { facts[$0.id]?.lastOpened != nil }?.id
    }
}

/// Receives quick actions, on a cold launch and while running.
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { route(item) }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        route(item)
        completionHandler(QuickActions.hostID(item) != nil)
    }

    private func route(_ item: UIApplicationShortcutItem) {
        guard let id = QuickActions.hostID(item) else { return }
        Task { @MainActor in IntentRouter.shared.pendingHostID = id }
    }
}
