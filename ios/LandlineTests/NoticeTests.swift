import XCTest
@testable import Landline

final class NoticeTests: XCTestCase {
    private let studio = Host(name: "studio", hostname: "studio.tail1.ts.net")
    private let rack = Host(name: "rack", hostname: "rack.tail1.ts.net")

    private func session(_ id: String, waiting text: String?? = nil) -> HostSession {
        var session = HostSession(id: id, shell: "/bin/zsh", createdAt: 0, attached: false, idleSecs: 0)
        if let text { session.attention = .init(secsAgo: 1, text: text) }
        return session
    }

    func testEachWaitIsAnnouncedOnce() {
        let first = AttentionNotices.plan(seen: [], answers: [(studio, [session("a", waiting: "Build done"), session("b")])])
        XCTAssertEqual(first.notices.map(\.title), ["studio needs you"])
        XCTAssertEqual(first.notices.first?.body, "Build done")
        XCTAssertEqual(first.notices.first?.hostID, studio.id)
        let again = AttentionNotices.plan(seen: first.seen, answers: [(studio, [session("a", waiting: "Build done")])])
        XCTAssertTrue(again.notices.isEmpty)
    }

    func testAWaitThatEndsCanBeAnnouncedAgain() {
        let first = AttentionNotices.plan(seen: [], answers: [(studio, [session("a", waiting: .some(nil))])])
        XCTAssertEqual(first.notices.first?.body, "A program there is waiting for you.")
        let cleared = AttentionNotices.plan(seen: first.seen, answers: [(studio, [session("a")])])
        XCTAssertTrue(cleared.seen.isEmpty)
        XCTAssertEqual(AttentionNotices.plan(seen: cleared.seen, answers: [(studio, [session("a", waiting: "x")])]).notices.count, 1)
    }

    func testAHostThatDidNotAnswerKeepsItsWaits() {
        let first = AttentionNotices.plan(seen: [], answers: [(studio, [session("a", waiting: "x")]), (rack, [session("r", waiting: "y")])])
        XCTAssertEqual(first.notices.count, 2)
        let onlyRack = AttentionNotices.plan(seen: first.seen, answers: [(rack, [])])
        XCTAssertTrue(onlyRack.seen.contains("\(studio.id.uuidString)|a"))
        XCTAssertFalse(onlyRack.seen.contains("\(rack.id.uuidString)|r"))
    }

    func testReminderTimes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Madrid"))
        func at(_ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: hour))! }
        let afternoon = SetupReminder.options(now: at(14), calendar: calendar)
        XCTAssertEqual(afternoon.map(\.label), ["In an hour", "This evening", "Tomorrow morning"])
        XCTAssertEqual(afternoon[1].date, at(19))
        XCTAssertEqual(calendar.component(.hour, from: afternoon[2].date), 9)
        XCTAssertEqual(calendar.component(.day, from: afternoon[2].date), 6)
        XCTAssertEqual(SetupReminder.options(now: at(18), calendar: calendar).map(\.label), ["In an hour", "Tomorrow morning"])
        for step in 0...4 {
            let text = SetupReminder.text(step: step)
            XCTAssertFalse((text.title + text.body).contains("\u{2014}"))
        }
    }

    @MainActor func testTheOfferComesWithOneLeftAndWithNone() {
        func free(_ used: Int) -> FreeSessions {
            FreeSessions(store: MemoryFreeSessionStore(.init(used: used)))
        }
        XCTAssertFalse(free(3).shouldOffer(lastOffered: nil))
        XCTAssertTrue(free(4).shouldOffer(lastOffered: nil))
        XCTAssertFalse(free(4).shouldOffer(lastOffered: 1))
        XCTAssertTrue(free(5).shouldOffer(lastOffered: 1))
        XCTAssertFalse(free(5).shouldOffer(lastOffered: 0))
        XCTAssertTrue(free(5).shouldOffer(lastOffered: nil), "someone who used them all at once")
    }
}
