import Foundation

// Two small helpers for working in a shell from a phone, kept free of UIKit so
// they can be tested as the byte strings they are.

/// Tap on the command line to put the cursor there.
///
/// A shell knows nothing of taps, so this is arrow keys: as many as the columns
/// between the cursor and the tap, on the cursor's own row only. Never in a
/// full-screen program or while a program asked for the mouse, where an arrow
/// means something else, and never past the end of what is typed, where it
/// would only beep.
enum TapToMove {
    /// SwiftTerm opens its edit menu for a tap this close to the cursor.
    static let nearCursor = 4

    static func arrows(cursorCol: Int, tapCol: Int, onCursorRow: Bool, lineEnd: Int,
                       applicationCursor: Bool) -> [UInt8]? {
        guard onCursorRow else { return nil }
        let target = min(tapCol, max(lineEnd, cursorCol))
        let delta = target - cursorCol
        guard abs(tapCol - cursorCol) >= nearCursor, delta != 0 else { return nil }
        let arrow: [UInt8] = delta > 0
            ? (applicationCursor ? [0x1b, 0x4f, 0x43] : [0x1b, 0x5b, 0x43])
            : (applicationCursor ? [0x1b, 0x4f, 0x44] : [0x1b, 0x5b, 0x44])
        return Array([[UInt8]](repeating: arrow, count: abs(delta)).joined())
    }
}

/// Searching where the history is.
///
/// The phone only holds what it has been sent. Inside tmux that is one screen,
/// because tmux keeps the scrollback, so the search is handed to tmux: its
/// command prompt runs copy mode and a backward plain-text search (not a
/// regular expression), which works in emacs and vi key tables alike. Needs
/// tmux 3.2 or later.
enum TmuxSearch {
    /// The keystrokes, or nil for a term the command line cannot carry safely.
    ///
    /// No Return at the end. The leader is the host's setting, and if it is not
    /// really tmux's prefix these keys land at the shell prompt instead; there
    /// they sit as visible text until the person presses Return, rather than
    /// running.
    static func keys(for term: String, leader: UInt8) -> [UInt8]? {
        guard !term.isEmpty, term.count <= 200,
              !term.contains(where: { "'\\;\"\n\r\t$".contains($0) || $0.asciiValue.map { $0 < 0x20 } == true })
        else { return nil }
        return [leader, UInt8(ascii: ":")]
            + Array("copy-mode ; send-keys -X search-backward-text '\(term)'".utf8)
    }
}
