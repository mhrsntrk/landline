import Foundation
import Observation
import Security

// The free part of Landline: a handful of real sessions, then the unlock.
//
// The rule, which has to fit in one sentence on the purchase screen: a session
// counts after a minute connected in all, and coming back within 30 minutes is the
// same session. So a failed setup costs nothing, a phone that locks or changes
// networks costs nothing, and a resize that rebuilds the screen costs nothing.
// A session in progress is never cut off, whatever the count says.

struct FreeSessionRecord: Codable, Equatable {
    var used = 0
    /// The last moment a counted session was known to be live.
    var lastLive: Date?
    /// Live seconds that have not yet made a session.
    var pending: TimeInterval = 0
}

protocol FreeSessionStore {
    func load() -> FreeSessionRecord?
    func save(_ record: FreeSessionRecord)
}

@MainActor @Observable
final class FreeSessions {
    static let allowance = 5
    static let minimumLive: TimeInterval = RatingPrompt.minimumLive
    static let sameSessionGap: TimeInterval = 30 * 60

    private(set) var record: FreeSessionRecord
    @ObservationIgnored private let store: any FreeSessionStore

    init(store: any FreeSessionStore = KeychainFreeSessionStore()) {
        self.store = store
        // An unreadable store is a new user, never a locked out one.
        record = store.load() ?? FreeSessionRecord()
    }

    var remaining: Int { max(0, Self.allowance - record.used) }

    /// The offer is shown once with one session left and once with none, after
    /// the session that got there, never in the middle of one.
    static let offeredKey = "freeSessions.offeredAt"
    static let offerPendingKey = "freeSessions.offerPending"

    func shouldOffer(lastOffered: Int?) -> Bool {
        remaining <= 1 && remaining < (lastOffered ?? Self.allowance)
    }

    /// Whether a terminal may open now without the unlock.
    func canOpen(at now: Date = .now) -> Bool { remaining > 0 || isSameSession(at: now) }

    /// Reports live time as it passes, and once more when the shell goes away.
    /// Short looks add up: a minute in six visits is a minute, or someone who
    /// only ever glances at a build would never use a session at all.
    func live(for seconds: TimeInterval, at now: Date = .now) {
        if isSameSession(at: now) {
            record.lastLive = now
        } else {
            record.pending += max(0, seconds)
            if record.pending >= Self.minimumLive {
                record.used += 1
                record.pending = 0
                record.lastLive = now
            }
        }
        store.save(record)
    }

    private func isSameSession(at now: Date) -> Bool {
        guard let last = record.lastLive, now >= last else { return false }
        return now.timeIntervalSince(last) < Self.sameSessionGap
    }
}

/// Kept in the Keychain because it outlives a reinstall. This device only, and
/// it holds a count and a time, nothing about what was connected to.
struct KeychainFreeSessionStore: FreeSessionStore {
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.mhrsntrk.Landline.freeSessions",
        kSecAttrAccount as String: "record",
    ]

    func load() -> FreeSessionRecord? {
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(read as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(FreeSessionRecord.self, from: data)
    }

    func save(_ record: FreeSessionRecord) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// For tests and demo runs.
final class MemoryFreeSessionStore: FreeSessionStore {
    var record: FreeSessionRecord?
    init(_ record: FreeSessionRecord? = nil) { self.record = record }
    func load() -> FreeSessionRecord? { record }
    func save(_ record: FreeSessionRecord) { self.record = record }
}
