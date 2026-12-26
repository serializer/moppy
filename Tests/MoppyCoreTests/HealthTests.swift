import XCTest
@testable import MoppyCore

final class HealthTests: XCTestCase {
    func reading(swap: Double = 0, pressure: Int = 1) -> Reading {
        var r = Reading(); r.ram = 1000; r.swap = UInt64(swap * 1000); r.pressure = pressure; return r
    }

    func testAHealthyMacScoresFull() {
        XCTAssertEqual(health(reading(), cpu: 0.4, gpu: 0.5, squeezed: 0, leftovers: 0),
                       Health(score: 100, label: "Good", reason: "Everything is running normally."))
    }

    func testTheReasonNamesTheBiggestCost() {
        let h = health(reading(swap: 0.5), cpu: 0.6, gpu: 0, squeezed: 0, leftovers: 1)
        XCTAssertEqual(h.score, 61); XCTAssertEqual(h.reason, "Memory has spilled to disk.")
    }

    func testTheScoreNeverGoesBelowZero() {
        var r = reading(swap: 9, pressure: 4); r.hot = true
        XCTAssertGreaterThanOrEqual(health(r, cpu: 1, gpu: 1, squeezed: 1, leftovers: 50).score, 0)
        XCTAssertEqual(health(r, cpu: 1, gpu: 1, squeezed: 1, leftovers: 50).label, "Strained")
    }

    func testAverageIgnoresAShortBurst() {
        XCTAssertLessThan(average(0.1, 1, elapsed: 5), 0.12)
        XCTAssertGreaterThan(average(0.1, 1, elapsed: 900), 0.9)
    }

    func testBusyAppsMustStayBusy() {
        var t = CPUTracker(); let d = Date()
        func u(_ cpu: Double) -> [Usage] { [Usage(pid: 1, cpu: cpu, name: "A"), Usage(pid: 2, cpu: 0, name: "B")] }
        XCTAssertNil(t.update(u(0), now: d).top)
        XCTAssertEqual(t.update(u(60), now: d + 60).top, "A")
        XCTAssertEqual(t.update(u(120), now: d + 120).busy, [BusyApp(pid: 1, name: "A", duration: 120)])
        XCTAssertTrue(t.update(u(121), now: d + 180).busy.isEmpty)
        XCTAssertEqual(t.update(u(181), now: d + 240).busy.first?.duration, 60)
    }

    func testNames() {
        XCTAssertEqual(appName("/Applications/Google Chrome.app/Contents/Frameworks/X Helper.app/Contents/MacOS/X"), "Google Chrome")
        XCTAssertEqual(appName("/usr/sbin/coreaudiod"), "coreaudiod")
    }

    func testNettopUsesTheSecondSample() {
        XCTAssertEqual(parseNettop(",bytes_in,bytes_out,\nold.1,999,999,\n,bytes_in,bytes_out,\nMy App.v2.7,5,10,\nb.3,1,1,\n"), "My App.v2")
    }

    func testUnusualActivityFindings() {
        var s = Snapshot()
        s.busy = [BusyApp(pid: 1, name: "A", duration: 600), BusyApp(pid: 2, name: "B", duration: 599)]
        s.upload = 2e6
        XCTAssertEqual(evaluate(s).map(\.id), ["busy-A", "upload"])
        s.procs = [Proc(pid: 9, age: 1, command: "/bin/sh ./gradlew build")]
        XCTAssertEqual(evaluate(s).map(\.id), ["upload"])
    }
}
