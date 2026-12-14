import Foundation

/// The bytes a clipboard paste puts on the wire.
///
/// Bracketed when the far end asked for it, like a snippet or an inserted
/// path, and sent as one chunk rather than SwiftTerm's three, so the start and
/// end markers can never arrive in different frames.
enum ClipboardPaste {
    private static let start: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e] // ESC [ 200 ~
    private static let end: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e]   // ESC [ 201 ~

    static func bytes(for text: String, bracketedPaste: Bool) -> [UInt8] {
        var body = Array(text.utf8)
        guard !body.isEmpty else { return [] }
        guard bracketedPaste else { return body }
        // A clipboard is somebody else's text. An end marker inside it would
        // close the paste early and run whatever follows as typed input, which
        // is the attack bracketed paste exists to stop, so it is taken out.
        while let range = body.firstRange(of: end) {
            body.removeSubrange(range)
        }
        guard !body.isEmpty else { return [] }
        return start + body + end
    }
}
