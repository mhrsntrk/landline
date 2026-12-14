import XCTest
@testable import Landline

/// What a clipboard paste puts on the wire, and the scroll it takes back first.
final class ClipboardPasteTests: XCTestCase {
    private let start: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e]
    private let end: [UInt8] = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e]

    func testBracketedPasteIsOneChunk() {
        let bytes = ClipboardPaste.bytes(for: "code#state", bracketedPaste: true)
        XCTAssertEqual(bytes, start + Array("code#state".utf8) + end)
    }

    func testUnbracketedPasteIsTheTextAlone() {
        XCTAssertEqual(ClipboardPaste.bytes(for: "ls -la", bracketedPaste: false), Array("ls -la".utf8))
    }

    func testAnEmptyClipboardSendsNothing() {
        XCTAssertEqual(ClipboardPaste.bytes(for: "", bracketedPaste: true), [])
        XCTAssertEqual(ClipboardPaste.bytes(for: "", bracketedPaste: false), [])
    }

    /// An end marker inside copied text would close the paste early and run
    /// what follows as typed input.
    func testAnEmbeddedEndMarkerCannotCloseThePasteEarly() {
        let hostile = "echo hi\u{1b}[201~rm -rf ~\r"
        let bytes = ClipboardPaste.bytes(for: hostile, bracketedPaste: true)
        XCTAssertEqual(Array(bytes.prefix(6)), start)
        XCTAssertEqual(Array(bytes.suffix(6)), end)
        let body = Array(bytes.dropFirst(6).dropLast(6))
        XCTAssertNil(body.firstRange(of: end))
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "echo hirm -rf ~\r")
    }

    func testANestedEndMarkerIsAlsoRemoved() {
        // Removing the inner marker must not leave a new one behind.
        let text = "a\u{1b}[20\u{1b}[201~1~b"
        let body = Array(ClipboardPaste.bytes(for: text, bracketedPaste: true).dropFirst(6).dropLast(6))
        XCTAssertNil(body.firstRange(of: end))
    }

    // MARK: Rewind ledger

    func testTheLedgerOwesWhatWentUp() {
        var ledger = WheelRewindLedger()
        ledger.record(3)
        ledger.record(2)
        XCTAssertEqual(ledger.pending, 5)
    }

    func testScrollingBackDownPaysTheLedgerOff() {
        var ledger = WheelRewindLedger()
        ledger.record(5)
        ledger.record(-2)
        XCTAssertEqual(ledger.pending, 3)
        ledger.record(-3)
        XCTAssertEqual(ledger.pending, 0)
    }

    /// Swiping down past the bottom scrolls nothing a rewind needs to undo,
    /// and must not bank credit against the next swipe up.
    func testTheLedgerNeverGoesNegative() {
        var ledger = WheelRewindLedger()
        ledger.record(-4)
        XCTAssertEqual(ledger.pending, 0)
        ledger.record(2)
        XCTAssertEqual(ledger.pending, 2)
    }

    func testResetClearsTheLedger() {
        var ledger = WheelRewindLedger()
        ledger.record(7)
        ledger.reset()
        XCTAssertEqual(ledger.pending, 0)
    }
}
