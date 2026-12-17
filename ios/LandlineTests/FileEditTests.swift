import XCTest
@testable import Landline

final class FileEditTests: XCTestCase {
    func testUntouchedGoesBackByteForByte() {
        for original in ["a\tb\r\nc\r\n", "no final newline", "mixed\r\nlines\n", "", "tab\there\n\n", "émoji 🙂\n"] {
            let buffer = EditBuffer(original)
            XCTAssertEqual(Array(buffer.saved(buffer.editable).utf8), Array(original.utf8), original)
        }
    }

    func testWindowsLineEndingsComeBack() {
        let buffer = EditBuffer("one\r\ntwo\r\n")
        XCTAssertTrue(buffer.crlf)
        XCTAssertEqual(buffer.editable, "one\ntwo\n")
        XCTAssertEqual(buffer.saved("one\ntwo\nthree\n"), "one\r\ntwo\r\nthree\r\n")
    }

    func testUnixAndMixedAreLeftAlone() {
        XCTAssertFalse(EditBuffer("a\nb\n").crlf)
        let mixed = EditBuffer("a\r\nb\n")
        XCTAssertFalse(mixed.crlf)
        XCTAssertEqual(mixed.saved("a\r\nb\nc\n"), "a\r\nb\nc\n")
    }

    func testEditDecodes() throws {
        let json = #"[{"id":"40da","name":"real.conf","bytes":25,"opened_at":1797548270}]"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let edits = try decoder.decode([HostEdit].self, from: Data(json.utf8))
        XCTAssertEqual(edits.first?.name, "real.conf")
        XCTAssertEqual(edits.first?.openedAt, 1797548270)
    }
}
