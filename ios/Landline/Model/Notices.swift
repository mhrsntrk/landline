import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

// Local notifications other than the old trial's. All of them are scheduled on
// the device: there is no push server, and there will not be one (SCOPE.md).

// MARK: - A machine needs you

/// "studio needs you": a program there rang the bell or sent a notification.
///
/// Found by asking the hosts from the background, which iOS allows now and
/// then, at times it picks. Only hosts the list may already ask are asked
/// (`HostActivity.mayAsk`), and a locked phone cannot read a host's secret,
/// so a host with one is skipped until the phone is unlocked. No unlock
/// attempt is ever spent on this.
enum AttentionNotices {
    static let enabledKey = "attentionNotices.enabled"
    /// Set once the person has answered the offer on the host list, either way.
    static let decidedKey = "attentionNotices.decided"
    /// `host|session` for every session already shown as waiting, so each wait
    /// is announced once. A session that stops waiting leaves the set, and its
    /// next wait is announced again.
    static let seenKey = "attentionNotices.seen"
    static let taskID = "com.landlineclient.app.attention"
    static let hostIDKey = "hostID"

    struct Notice: Equatable {
        let id: String
        let hostID: UUID
        let title: String
        let body: String
    }

    /// What to announce, and what counts as seen afterwards. Only the hosts in
    /// `answers` are judged; a host that did not answer keeps its entries.
    static func plan(seen: Set<String>, answers: [(host: Host, sessions: [HostSession])]) -> (notices: [Notice], seen: Set<String>) {
        let answered = Set(answers.map { $0.host.id.uuidString })
        var next = seen.filter { !answered.contains(String($0.prefix { $0 != "|" })) }
        var notices: [Notice] = []
        for (host, sessions) in answers {
            for session in sessions {
                guard let attention = session.attention else { continue }
                let key = "\(host.id.uuidString)|\(session.id)"
                next.insert(key)
                guard !seen.contains(key) else { continue }
                let text = attention.text?.trimmingCharacters(in: .whitespacesAndNewlines)
                notices.append(Notice(
                    id: "landline.attention.\(key)", hostID: host.id,
                    title: "\(host.displayName) needs you",
                    body: (text?.isEmpty == false ? text! : "A program there is waiting for you.")))
            }
        }
        return (notices, next)
    }

    static func seen(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: seenKey) ?? [])
    }

    /// The host list saw these waits on screen, so they need no notification.
    static func markSeen(_ host: Host, sessions: [HostSession], defaults: UserDefaults = .standard) {
        let next = plan(seen: seen(defaults), answers: [(host, sessions)]).seen
        defaults.set(next.sorted(), forKey: seenKey)
    }

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: enabledKey) }

    /// Asks the hosts, posts what is new, and books the next check.
    static func check(store: HostStore = HostStore(), defaults: UserDefaults = .standard) async {
        guard isEnabled(defaults) else { return }
        defer { scheduleNextCheck(defaults: defaults) }
        let api = HostAPI()
        let hosts = store.hosts.filter { HostActivity.mayAsk($0, defaults: defaults) }
        var answers: [(Host, [HostSession])] = []
        await withTaskGroup(of: (Host, [HostSession])?.self) { group in
            for host in hosts {
                let secret = Keychain.unlockSecret(hostID: host.id) ?? ""
                group.addTask {
                    // iOS gives a background refresh about thirty seconds.
                    try? await withThrowingTaskGroup(of: (Host, [HostSession])?.self) { race in
                        race.addTask { (host, try await api.sessions(on: host, secret: secret)) }
                        race.addTask { try await Task.sleep(for: .seconds(12)); return nil }
                        defer { race.cancelAll() }
                        return try await race.next() ?? nil
                    }
                }
            }
            for await answer in group { if let answer { answers.append(answer) } }
        }
        let result = plan(seen: seen(defaults), answers: answers)
        defaults.set(result.seen.sorted(), forKey: seenKey)
        let center = UNUserNotificationCenter.current()
        for notice in result.notices {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            content.threadIdentifier = notice.hostID.uuidString
            content.userInfo = [hostIDKey: notice.hostID.uuidString]
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
        }
    }

    static func scheduleNextCheck(defaults: UserDefaults = .standard) {
        guard isEnabled(defaults) else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Turns the notices on or off. On asks iOS for permission first and stays
    /// off if it is refused.
    @MainActor @discardableResult
    static func set(_ on: Bool, defaults: UserDefaults = .standard) async -> Bool {
        defaults.set(true, forKey: decidedKey)
        var allowed = on
        if on {
            allowed = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])) ?? false
        }
        defaults.set(allowed, forKey: enabledKey)
        scheduleNextCheck(defaults: defaults)
        return allowed
    }
}

// MARK: - Finish setting up

/// One reminder to come back to the setup guide, booked only when asked for.
enum SetupReminder {
    static let id = "landline.setup.reminder"
    static let atKey = "setup.reminderAt"

    struct Option: Equatable {
        let label: String
        let date: Date
    }

    /// In an hour; this evening, if it is still afternoon; tomorrow morning.
    static func options(now: Date, calendar: Calendar = .current) -> [Option] {
        var options = [Option(label: "In an hour", date: now.addingTimeInterval(3600))]
        if let evening = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now),
           evening.timeIntervalSince(now) >= 2 * 3600 {
            options.append(Option(label: "This evening", date: evening))
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) {
            options.append(Option(label: "Tomorrow morning", date: morning))
        }
        return options
    }

    static func text(step: Int) -> (title: String, body: String) {
        guard step > 0 else {
            return ("Set up Landline", "Have your computer nearby. It takes about five minutes.")
        }
        return ("Finish setting up Landline", "You were on step \(step) of \(SetupStep.count). Have your computer nearby.")
    }

    /// Returns false when notifications are not allowed.
    @MainActor
    static func book(at date: Date, step: Int, defaults: UserDefaults = .standard) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let words = text(step: step)
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.body
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        try? await center.add(UNNotificationRequest(
            identifier: id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        defaults.set(date, forKey: atKey)
        return true
    }

    static func cancel(defaults: UserDefaults = .standard) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        defaults.removeObject(forKey: atKey)
    }
}

// MARK: - Taps

/// Shows a notice that arrives while the app is open, and opens the machine a
/// "needs you" notice names, through the same route a Shortcut takes.
final class NoticeDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Only to hear quick actions: SwiftUI still owns the window.
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo[AttentionNotices.hostIDKey] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run { IntentRouter.shared.pendingHostID = id }
    }
}
