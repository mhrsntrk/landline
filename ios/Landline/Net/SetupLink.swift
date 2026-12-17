import Foundation

/// The code `landlined` prints: `landline://add?host=macbook.tail1234.ts.net`.
/// `crates/landlined/src/pair.rs` is the other half.
///
/// Anything can open this link, a web page included, so it carries a name and
/// nothing else, only a tailnet name is accepted, and the app asks before it
/// saves or connects.
enum SetupLink {
    static func hostname(from text: String) -> String? {
        guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "landline", parts.host?.lowercased() == "add",
              let raw = parts.queryItems?.first(where: { $0.name == "host" })?.value
        else { return nil }
        let name = raw.lowercased()
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        guard name.count <= 253, name.hasSuffix(".ts.net"), labels.count >= 4,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && $0.allSatisfy(allowed.contains) })
        else { return nil }
        return name
    }
}

/// Whether Tailscale is switched on, on this device.
///
/// iOS does not let an app ask about another app, but the VPN is a network
/// interface, and Tailscale gives each device an IPv6 address from one prefix
/// that nobody else uses.
enum TailscaleStatus {
    static func isOn() -> Bool {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return false }
        defer { freeifaddrs(head) }
        var next = head
        while let item = next {
            next = item.pointee.ifa_next
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET6) else { continue }
            let bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
            }
            if isTailscale(bytes) { return true }
        }
        return false
    }

    /// fd7a:115c:a1e0::/48
    static func isTailscale(_ ipv6: [UInt8]) -> Bool {
        ipv6.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0])
    }
}
