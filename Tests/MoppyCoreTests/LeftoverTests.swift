import XCTest
@testable import MoppyCore

final class LeftoverTests: XCTestCase {
    func proc(_ pid: Int32, parent: Int32 = 1, age: Double = 90000, _ path: String, args: String = "") -> Proc {
        Proc(pid: pid, parent: parent, age: age, memory: 50 << 20, command: path + args, path: path)
    }

    func snap(_ procs: [Proc], idle: Double = 3600) -> Snapshot {
        var s = Snapshot()
        s.procs = procs
        s.idle = Dictionary(uniqueKeysWithValues: procs.map { ($0.pid, idle) })
        return s
    }

    func testFindsAnyDetachedIdleProcessWithItsChildren() {
        let found = leftovers(snap([proc(5, "/opt/bin/node", args: " /x/server.js"), proc(6, parent: 5, "/bin/sh")]))
        XCTAssertEqual(found.map(\.name), ["x/server.js"])
        XCTAssertEqual(found.first?.pids, [5, 6])
        XCTAssertEqual(found.first?.memory, 100 << 20)
    }

    func testLeavesOutAnythingStillInUse() {
        XCTAssertTrue(leftovers(snap([proc(5, parent: 99, "/opt/bin/x")])).isEmpty, "has a parent")
        XCTAssertTrue(leftovers(snap([proc(5, age: 60, "/opt/bin/x")])).isEmpty, "new")
        XCTAssertTrue(leftovers(snap([proc(5, "/opt/bin/x")], idle: 60)).isEmpty, "working")
        XCTAssertTrue(leftovers(snap([proc(5, "/usr/libexec/x"), proc(6, "/opt/bin/tmux")])).isEmpty, "system or terminal")
        var s = snap([proc(5, "/opt/bin/x"), proc(6, "/opt/bin/y")])
        s.services = [5]; s.kept = ["y"]
        XCTAssertTrue(leftovers(s).isEmpty, "a service, or kept")
    }

    func testABusyChildProtectsTheGroup() {
        var s = snap([proc(5, "/opt/bin/x"), proc(6, parent: 5, "/opt/bin/worker")])
        s.idle[6] = 0
        XCTAssertTrue(leftovers(s).isEmpty)
    }

    func testLeftoversAndAppsAreNeverAutomatic() {
        var s = snap([proc(5, "/opt/bin/x")])
        s.idleApps = [IdleApp(id: "a", name: "A", memory: 1 << 30, unused: 3 * 86400),
                      IdleApp(id: "b", name: "B", memory: 1 << 30, unused: 3600)]
        let f = evaluate(s)
        XCTAssertEqual(f.map(\.id), ["left-x", "app-a"])
        XCTAssertFalse(f.contains { $0.automatic })
    }
}
