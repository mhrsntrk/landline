import XCTest
@testable import Landline

final class ReachTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNoAnswerUsesWhatIsKnown() {
        XCTAssertEqual(HostDiagnosis.noAnswer.advice(SilenceContext(tailscaleOn: false)),
                       "Tailscale looks off on this device. Open it and switch it on.")
        XCTAssertEqual(HostDiagnosis.noAnswer.advice(SilenceContext()), HostDiagnosis.noAnswer.advice)
        let asleep = HostDiagnosis.noAnswer.advice(SilenceContext(
            anotherAnswers: true, fact: HostFact(lastSeen: now.addingTimeInterval(-7200), sleepMinutes: 10)), now: now)!
        XCTAssertTrue(asleep.contains("sleeps after 10 min"), asleep)
        XCTAssertTrue(asleep.contains("Last answered"), asleep)
        let unknown = HostDiagnosis.noAnswer.advice(SilenceContext(anotherAnswers: true), now: now)!
        XCTAssertTrue(unknown.contains("asleep, switched off"), unknown)
        // A refusal is not a silence: context changes nothing there.
        XCTAssertEqual(HostDiagnosis.loginNotAllowed.advice(SilenceContext(tailscaleOn: false)),
                       HostDiagnosis.loginNotAllowed.advice)
        for diagnosis in [HostDiagnosis.noAnswer, .nameDoesNotResolve] {
            XCTAssertFalse((diagnosis.advice(SilenceContext(anotherAnswers: true)) ?? "").contains("\u{2014}"))
        }
    }

    func testQuickActionsPutTheLastOpenedFirst() {
        let a = Host(name: "a", hostname: "a.t.ts.net"), b = Host(name: "b", hostname: "b.t.ts.net"),
            c = Host(name: "c", hostname: "c.t.ts.net")
        XCTAssertEqual(QuickActions.ranked([a, b, c], facts: [:]).map(\.name), ["a", "b", "c"])
        let facts = [c.id: HostFact(lastOpened: now), b.id: HostFact(lastOpened: now.addingTimeInterval(-60))]
        XCTAssertEqual(QuickActions.ranked([a, b, c], facts: facts).map(\.name), ["c", "b", "a"])
    }

    func testOpenLastIsOffUntilAskedFor() {
        let name = "ReachTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let a = Host(name: "a", hostname: "a.t.ts.net")
        HostFacts.update(a.id, defaults) { $0.lastOpened = now }
        XCTAssertNil(QuickActions.lastOpened([a], defaults: defaults))
        defaults.set(true, forKey: QuickActions.openLastKey)
        XCTAssertEqual(QuickActions.lastOpened([a], defaults: defaults), a.id)
        XCTAssertNil(QuickActions.lastOpened([Host(name: "x", hostname: "x.t.ts.net")], defaults: defaults))
    }
}
