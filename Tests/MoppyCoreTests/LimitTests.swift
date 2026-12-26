import XCTest
@testable import MoppyCore

final class LimitTests: XCTestCase {
    func testChoicesAreSoundAndBadValuesAreIgnored() {
        for l in Limit.allCases {
            XCTAssertEqual(l.choices, l.choices.sorted()); XCTAssertEqual(Set(l.choices.map(l.text)).count, l.choices.count, l.rawValue)
        }
        let s = LimitSet(["tabs": 7 * 86400, "servers": 1, "agents": -5, "nonsense": 3])
        XCTAssertEqual(s[.tabs], 7 * 86400); XCTAssertEqual(s[.servers], 6 * 3600); XCTAssertEqual(s[.agents], 2 * 3600)
        XCTAssertEqual(Array(s.changed.keys), ["tabs"])
        XCTAssertEqual(LimitSet(["tabs": 3 * 86400]), LimitSet())
    }

    func testStandardLimitsHaveNotMoved() {
        let hour = 3600.0, day = 86400.0, gb = 1_073_741_824.0
        let expected: [Limit: Double] = [.gradle: hour / 2, .tools: 2 * hour, .leftovers: 12 * hour, .agents: 2 * hour, .servers: 6 * hour, .containers: 3 * hour,
                                         .simulators: 6 * hour, .worktrees: 7 * day, .tabs: 3 * day, .chrome: 8 * gb, .apps: 2 * day, .caches: 10 * gb]
        for l in Limit.allCases { XCTAssertEqual(l.standard, expected[l], l.rawValue) }
    }

    func testTabsFollowTheLimit() {
        let now = Date(), t = Tab(id: "1", url: "https://example.com", title: "x", active: false), seen = [t.key: now - 5 * 86400]
        XCTAssertEqual(visit([t], seen: seen, now: now).stale.count, 1)
        XCTAssertEqual(visit([t], seen: seen, unused: 7 * 86400, now: now).stale.count, 0)
        var s = Snapshot(); s.staleTabs = [t]; s.limits[.tabs] = 86400
        XCTAssertEqual(evaluate(s).first?.title, "1 Chrome tab not opened for 1 day")
    }

    func testFindingsFollowTheLimits() {
        var s = Snapshot()
        s.servers = [Server(pid: 5, name: "n", project: "p", ports: [1], age: 2 * 3600, connected: false, pids: [5])]
        s.idle = [5: 7200]
        s.caches = [Cache(name: "npm", size: 6 << 30)]
        XCTAssertTrue(evaluate(s).isEmpty)
        s.limits[.servers] = 3600; s.limits[.caches] = 5 * 1_073_741_824
        XCTAssertEqual(evaluate(s).map(\.id), ["server-5", "disk"])
    }
}
