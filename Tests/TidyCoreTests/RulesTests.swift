import XCTest
@testable import TidyCore

final class RulesTests: XCTestCase {
    let daemon = "/opt/homebrew/Cellar/openjdk/26/bin/java --add-opens=x -Xmx6g -cp /g.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.7.1"

    func snap(_ procs: [Proc], idle: [Int32: TimeInterval] = [:]) -> Snapshot {
        var s = Snapshot(); s.procs = procs; s.idle = idle; return s
    }

    func testIdleGradleIsStoppedAutomatically() {
        let f = evaluate(snap([Proc(pid: 1, age: 9999, memory: 3 << 30, command: daemon)], idle: [1: 1800]))
        XCTAssertEqual(f.first?.action, .stop([1])); XCTAssertEqual(f.first?.automatic, true)
    }

    func testGradleIsLeftAloneDuringABuildOrBeforeTheLimit() {
        let p = Proc(pid: 1, age: 9999, command: daemon)
        let build = Proc(pid: 2, age: 5, command: "/bin/zsh -c ./gradlew test")
        XCTAssertTrue(evaluate(snap([p, build], idle: [1: 9999])).isEmpty)
        XCTAssertTrue(evaluate(snap([p], idle: [1: 1799])).isEmpty)
        XCTAssertTrue(evaluate(snap([p])).isEmpty)
    }

    func testMentioningGradleDaemonDoesNotMakeAProcessADaemon() {
        XCTAssertFalse(Proc(pid: 1, age: 1, command: "/bin/zsh -c pgrep org.gradle.launcher.daemon.bootstrap.GradleDaemon").isGradleDaemon)
    }

    func testOnlyOldUploadsAreStopped() {
        let c = "/w/firebase-ios-sdk/Crashlytics/upload-symbols --build-phase"
        let f = evaluate(snap([Proc(pid: 1, age: 90000, command: c), Proc(pid: 2, age: 60, command: c)]))
        XCTAssertEqual(f.map(\.action), [.stop([1])])
    }

    func testSimulatorsAreNeverAutomatic() {
        let id = "00000000-0000-0000-0000-000000000001"
        var s = snap([Proc(pid: 1, age: 90000, command: "launchd_sim /U/CoreSimulator/Devices/\(id)/data/x.plist")])
        s.simulators = [Simulator(id: id, name: "iPhone"), Simulator(id: "NEW", name: "Agent")]
        s.knownSimulators = [id]
        let f = evaluate(s)
        XCTAssertEqual(f.map(\.action), [.deleteSimulator("NEW"), .shutDownSimulator(id)])
        XCTAssertFalse(f.contains { $0.automatic })
        XCTAssertNotNil(f[0].confirm)
    }

    func testIdleTracker() {
        var t = IdleTracker(); let d = Date()
        func p(_ cpu: Double, _ age: Double) -> [Proc] { [Proc(pid: 1, age: age, cpu: cpu, command: "x")] }
        XCTAssertNil(t.update(p(10, 100), now: d)[1])
        XCTAssertEqual(t.update(p(10.5, 400), now: d + 300)[1], 300)
        XCTAssertEqual(t.update(p(60, 700), now: d + 600)[1], 0)
        XCTAssertNil(t.update(p(61, 5), now: d + 900)[1], "a reused PID starts over")
    }

    func testParsing() {
        XCTAssertEqual(parseElapsed("02:05"), 125)
        XCTAssertEqual(parseElapsed("1-01:00:01"), 90001)
    }
}
