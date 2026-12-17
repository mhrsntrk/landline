import Foundation

/// One file `landlined edit` is waiting on, as `GET /v1/edits` reports it.
struct HostEdit: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let bytes: Int
    let openedAt: Int

    /// The name as VoiceOver should say it: `site.conf` is "site dot conf".
    var spokenName: String { name.replacingOccurrences(of: ".", with: " dot ") }
}

/// The text as the editor holds it, and back.
///
/// A text view on iOS is not trusted with `\r\n`, so a file whose lines all end
/// that way is edited with `\n` and gets `\r\n` back on save. Anything else
/// (tabs, a missing final newline, mixed endings) passes through untouched,
/// and a file nobody changed goes back byte for byte.
struct EditBuffer: Equatable {
    let original: String
    let crlf: Bool

    init(_ original: String) {
        self.original = original
        let crlfCount = original.components(separatedBy: "\r\n").count - 1
        let lfCount = original.components(separatedBy: "\n").count - 1
        crlf = crlfCount > 0 && crlfCount == lfCount
    }

    /// What the editor shows.
    var editable: String { crlf ? original.replacingOccurrences(of: "\r\n", with: "\n") : original }

    /// What goes back to the host for what the editor holds.
    func saved(_ edited: String) -> String {
        guard edited != editable else { return original }
        return crlf ? edited.replacingOccurrences(of: "\n", with: "\r\n") : edited
    }
}
