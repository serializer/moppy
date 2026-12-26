import XCTest
@testable import MoppyCore

final class PopupTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func opens(_ m: PopupMode, _ ids: Set<String>, _ score: Int, covered: Bool = false, _ p: Popup = Popup()) -> Bool {
        var p = p; return p.shouldOpen(m, ids: ids, score: score, covered: covered, now: now)
    }

    func testAHighScoreStaysQuiet() {
        XCTAssertFalse(opens(.matters, ["saver", "gradle"], 90))
        XCTAssertFalse(opens(.matters, ["gradle"], 60)); XCTAssertTrue(opens(.matters, ["gradle"], 59))
        XCTAssertFalse(opens(.matters, [], 10), "there's nothing to show")
        XCTAssertTrue(opens(.matters, ["auto-1"], 95), "you asked it to ask")
        XCTAssertTrue(opens(.always, ["saver"], 95)); XCTAssertFalse(opens(.never, ["gradle", "auto-1"], 5))
    }

    func testComingBackIsntNew() {
        var p = Popup(); p.show(["swap"], now: now)
        XCTAssertFalse(p.shouldOpen(.always, ids: [], score: 50, covered: false, now: now + 300))
        XCTAssertFalse(p.shouldOpen(.always, ids: ["swap"], score: 50, covered: false, now: now + 600))
        XCTAssertFalse(p.hasNew(["swap"])); XCTAssertTrue(p.hasNew(["swap", "gradle"]))
        for h in 1...40 { XCTAssertFalse(p.shouldOpen(.always, ids: ["swap"], score: 50, covered: false, now: now + Double(h) * 3600), "it never left") }
        XCTAssertTrue(p.shouldOpen(.always, ids: ["swap"], score: 50, covered: false, now: now + 70 * 3600))
    }

    func testWhatWasHeldBackOpensLater() {
        var p = Popup()
        XCTAssertFalse(p.shouldOpen(.matters, ids: ["gradle"], score: 90, covered: false, now: now))
        XCTAssertFalse(p.shouldOpen(.matters, ids: ["gradle"], score: 40, covered: true, now: now + 300))
        XCTAssertTrue(p.shouldOpen(.matters, ids: ["gradle"], score: 40, covered: false, now: now + 600))
    }
}
