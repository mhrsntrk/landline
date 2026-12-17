import Foundation

// What the app last learned about each machine while it was answering, kept so
// a machine that has gone quiet can still be talked about: when it was last
// seen, and whether it is set to fall asleep. On the device only.

struct HostFact: Codable, Equatable {
    var lastSeen: Date?
    /// When a terminal on it was last opened, for the icon's quick actions.
    var lastOpened: Date?
    /// Minutes idle before it sleeps on power, 0 for never, from `/v1/status`.
    var sleepMinutes: Int?
}

enum HostFacts {
    static let defaultsKey = "hostFacts"

    static func all(_ defaults: UserDefaults = .standard) -> [UUID: HostFact] {
        guard let data = defaults.data(forKey: defaultsKey),
              let raw = try? JSONDecoder().decode([String: HostFact].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }

    static func fact(for id: UUID, _ defaults: UserDefaults = .standard) -> HostFact {
        all(defaults)[id] ?? HostFact()
    }

    static func update(_ id: UUID, _ defaults: UserDefaults = .standard, _ change: (inout HostFact) -> Void) {
        var facts = all(defaults)
        var fact = facts[id] ?? HostFact()
        change(&fact)
        facts[id] = fact
        let raw = Dictionary(uniqueKeysWithValues: facts.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: defaultsKey) }
    }
}

/// What the row knows beyond the probe, for a machine that is not answering.
struct SilenceContext: Equatable {
    /// Tailscale is on, on this device.
    var tailscaleOn = true
    /// Some other saved machine answered the same round of probes, so this
    /// phone's network and Tailscale are fine.
    var anotherAnswers = false
    var fact = HostFact()
}
