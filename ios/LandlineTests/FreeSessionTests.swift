import Security
import XCTest
@testable import Landline

@MainActor final class FreeSessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// A terminal held open, reporting as the screen does.
    private func hold(_ free: FreeSessions, from: Double, to: Double) {
        for minute in stride(from: from, through: to, by: 1) { free.live(for: 60, at: at(minute)) }
    }

    func testANewUserHasEverySession() {
        let free = FreeSessions(store: MemoryFreeSessionStore())
        XCTAssertEqual(free.remaining, FreeSessions.allowance)
        XCTAssertTrue(free.canOpen(at: start))
    }

    func testComingBackWithinHalfAnHourIsTheSameSession() {
        let free = FreeSessions(store: MemoryFreeSessionStore())
        hold(free, from: 0, to: 90)
        free.live(for: 60, at: at(119))
        XCTAssertEqual(free.remaining, FreeSessions.allowance - 1)
        free.live(for: 10, at: at(120))
        free.live(for: 60, at: at(151))
        XCTAssertEqual(free.remaining, FreeSessions.allowance - 2)
    }

    func testShortLooksAddUpToASession() {
        let store = MemoryFreeSessionStore()
        FreeSessions(store: store).live(for: 25, at: at(0))
        FreeSessions(store: store).live(for: 25, at: at(60))
        XCTAssertEqual(FreeSessions(store: store).remaining, FreeSessions.allowance)
        FreeSessions(store: store).live(for: 25, at: at(120))
        XCTAssertEqual(FreeSessions(store: store).remaining, FreeSessions.allowance - 1)
        FreeSessions(store: store).live(for: 25, at: at(125))
        XCTAssertEqual(FreeSessions(store: store).remaining, FreeSessions.allowance - 1)
    }

    func testTheLastSessionCanBeResumedButNotReplaced() {
        let free = FreeSessions(store: MemoryFreeSessionStore(.init(used: FreeSessions.allowance - 1)))
        hold(free, from: 0, to: 60)
        XCTAssertEqual(free.remaining, 0)
        XCTAssertTrue(free.canOpen(at: at(89)))
        XCTAssertFalse(free.canOpen(at: at(90)))
    }

    func testTurningTheClockBackDoesNotExtendASession() {
        let free = FreeSessions(store: MemoryFreeSessionStore(.init(used: FreeSessions.allowance, lastLive: at(0))))
        XCTAssertFalse(free.canOpen(at: at(-1)))
    }

    func testTheCountSurvivesARelaunch() {
        let store = MemoryFreeSessionStore()
        FreeSessions(store: store).live(for: 60, at: start)
        XCTAssertEqual(FreeSessions(store: store).remaining, FreeSessions.allowance - 1)
    }

    func testTheKeychainRecordRoundTrips() throws {
        // An unsigned simulator build (CI) has no keychain at all.
        let probe: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "landline.test.probe",
                                    kSecValueData as String: Data([1])]
        let status = SecItemAdd(probe as CFDictionary, nil)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: "landline.test.probe"] as CFDictionary)
        try XCTSkipIf(status == errSecMissingEntitlement, "no keychain in an unsigned build")
        let store = KeychainFreeSessionStore()
        let before = store.load()
        defer { store.save(before ?? FreeSessionRecord()) }
        for used in [2, 3] {
            let record = FreeSessionRecord(used: used, lastLive: start)
            store.save(record)
            XCTAssertEqual(store.load(), record)
        }
    }

    func testOnlyATailnetNameIsReadFromACode() {
        XCTAssertEqual(SetupLink.hostname(from: "landline://add?host=macbook.tail1234.ts.net"), "macbook.tail1234.ts.net")
        XCTAssertEqual(SetupLink.hostname(from: "LANDLINE://add?host=MacBook.tail1234.ts.net\n"), "macbook.tail1234.ts.net")
        for bad in ["https://add?host=macbook.tail1234.ts.net", "landline://open?host=macbook.tail1234.ts.net",
                    "landline://add", "landline://add?host=evil.example.com", "landline://add?host=ts.net",
                    "landline://add?host=a.ts.net", "landline://add?host=a..ts.net",
                    "landline://add?host=evil.com/x.tail1.ts.net", "landline://add?host=a%0Ab.tail1.ts.net",
                    "landline://add?host=user@a.tail1.ts.net", "landline://add?host=evil.ts.net.example.com"] {
            XCTAssertNil(SetupLink.hostname(from: bad), bad)
        }
    }

    func testTailscaleIsKnownByItsAddressPrefix() {
        XCTAssertTrue(TailscaleStatus.isTailscale([0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0, 0, 1]))
        XCTAssertFalse(TailscaleStatus.isTailscale([0xfd, 0x7a, 0x11, 0x5c, 0, 0, 0, 1]))
        XCTAssertFalse(TailscaleStatus.isTailscale([0xfe, 0x80]))
    }

    func testTheAgentPromptNamesItsStopsAndHasNoDashes() {
        let prompt = HostSetup.agentPrompt
        for needle in [HostSetup.skillURL, "sudo", "sign in to Tailscale", "landlined doctor", "landlined qr"] {
            XCTAssertTrue(prompt.contains(needle), needle)
        }
        XCTAssertFalse(prompt.contains("\u{2014}"))
    }
}
