import XCTest
@testable import MoppyCore

final class AutomationTests: XCTestCase {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func testDailyRunsOnceAndCatchesUp() {
        var a = Automation(name: "x", when: .daily(hour: 19, minute: 0), what: [.servers])
        let noon = utc.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: 12))!
        XCTAssertFalse(isDue(a, score: 90, now: noon, calendar: utc))
        let late = noon + 10 * 3600
        XCTAssertTrue(isDue(a, score: 90, now: late, calendar: utc), "the Mac was asleep at 19:00")
        a.lastRun = late
        XCTAssertFalse(isDue(a, score: 90, now: late + 60, calendar: utc))
        XCTAssertTrue(isDue(a, score: 90, now: late + 86400, calendar: utc))
        a.isOn = false
        XCTAssertFalse(isDue(a, score: 90, now: late + 86400, calendar: utc))
    }

    func testExpiryAndStrain() {
        let now = Date()
        var a = Automation(name: "x", when: .strained, what: [.builds])
        XCTAssertFalse(isDue(a, score: 60, now: now)); XCTAssertTrue(isDue(a, score: 59, now: now))
        a.expires = now - 1
        XCTAssertFalse(isDue(a, score: 10, now: now))
    }

    func snapshot() -> Snapshot {
        var s = Snapshot()
        func server(_ pid: Int32, connected: Bool = false) -> Server { Server(pid: pid, name: "vite", project: "p\(pid)", ports: [1], age: 9000, connected: connected, pids: [pid]) }
        s.servers = [server(1), server(2, connected: true), server(3), server(4)]
        s.idle = [1: 9000, 2: 9000, 3: 10, 4: 9000]
        s.origins = [4: Origin(agent: "Codex", session: "z", ended: true)]
        return s
    }

    func testNothingInUseIsATarget() {
        let s = snapshot()
        XCTAssertEqual(targets(Automation(name: "x", when: .strained, what: [.servers]), s).map(\.id), ["server-1", "server-4"], "2 is connected, 3 is busy")
        XCTAssertEqual(targets(Automation(name: "x", when: .sessionEnds, what: [.servers]), s).map(\.id), ["server-4"])
        XCTAssertTrue(targets(Automation(name: "x", when: .idle(hours: 3), what: [.servers]), s).isEmpty)
    }

    func testBuildsAndThingsThatWouldLoseWorkAreLeftAlone() {
        var s = Snapshot()
        s.procs = [Proc(pid: 1, age: 9, command: "/x/java -cp x org.gradle.launcher.daemon.bootstrap.GradleDaemon", path: "/x/java"), Proc(pid: 2, age: 9, command: "/x/py -m ipykernel_launcher", path: "/x/py")]
        s.idle = [1: 9000, 2: 9000]
        let a = Automation(name: "x", when: .strained, what: [.builds])
        XCTAssertEqual(targets(a, s).map(\.id), ["gradle"], "a notebook's memory would be lost")
        s.procs.append(Proc(pid: 3, age: 1, command: "/bin/sh ./gradlew test", path: "/bin/sh"))
        XCTAssertTrue(targets(a, s).isEmpty)
    }

    func testOnlyReversibleThingsAreAllowed() {
        XCTAssertTrue(Automation(name: "x", when: .strained, what: [.agents, .chrome, .apps, .disk]).what.isEmpty)
        XCTAssertNotNil(problem(Automation(name: "x", when: .strained, what: [.agents]), existing: []))
        XCTAssertNotNil(problem(Automation(name: "x", when: .idle(hours: 0), what: [.servers]), existing: []))
        XCTAssertNotNil(problem(Automation(name: "end of DAY", when: .strained, what: [.servers]), existing: Automation.presets))
        for p in Automation.presets { XCTAssertNil(problem(p, existing: [])); XCTAssertEqual(p.mode, .ask) }
    }
}
