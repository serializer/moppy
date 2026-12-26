import XCTest
@testable import MoppyCore

final class MemoryTests: XCTestCase {
    let g: UInt64 = 1 << 30, d = Date(timeIntervalSince1970: 1_000_000)

    func testAFlickeringWarningDoesNotMakeTheScoreJump() {
        var average: Double? = 0, scores: [Int] = []
        for i in 0..<240 {
            var r = Reading(); r.ram = 1000; r.pressure = i % 4 < 2 ? 2 : 1
            average = MoppyCore.average(average, squeeze(r.pressure), elapsed: 5)
            scores.append(health(r, cpu: 0, gpu: 0, squeezed: average!, leftovers: 0).score)
        }
        for (a, b) in zip(scores, scores.dropFirst()) { XCTAssertLessThanOrEqual(abs(a - b), 1) }
        XCTAssertEqual(Double(scores.last!), 90, accuracy: 2)
    }

    func testCriticalPressureCountsAtOnce() {
        var r = Reading(); r.ram = 1000; r.pressure = 4
        let h = health(r, cpu: 0, gpu: 0, squeezed: 0, leftovers: 0)
        XCTAssertEqual(h, Health(score: 65, label: "Fair", reason: "Memory is running out.", memoryCost: 35))
    }

    func testUsersAreAddedUpAndGrowthIsNoticed() {
        var t = MemoryTracker()
        XCTAssertEqual(t.update([("A", g), ("A", g), ("B", 3 * g)], now: d), [MemoryUser(name: "B", memory: 3 * g), MemoryUser(name: "A", memory: 2 * g, count: 2)])
        let next = t.update([("A", 5 * g), ("C", g)], now: d + 60)
        XCTAssertEqual(next.map(\.change), [Int64(3 * g), Int64(g)])
        XCTAssertEqual(next[0].detail, "5.0 GB, up 3.0 GB recently")
        XCTAssertEqual(t.update([("A", 5 * g)], now: d + 900)[0].change, 0)
    }

    func testATightMomentRemembersTheCause() {
        let grown = [MemoryUser(name: "A", memory: g, change: Int64(g))]
        XCTAssertNil(TightMoment.update(nil, pressure: 1, users: grown, now: d))
        let first = TightMoment.update(nil, pressure: 2, users: grown, now: d)
        let later = TightMoment.update(first, pressure: 2, users: [MemoryUser(name: "B", memory: g)], now: d + 30)
        XCTAssertEqual(later, TightMoment(at: d + 30, name: "A", growth: Int64(g)))
        XCTAssertEqual(later?.sentence("9:41"), "Memory was tight at 9:41. A had just grown by 1.0 GB.")
        XCTAssertEqual(TightMoment.update(later, pressure: 1, users: [], now: d + 60), later)
        XCTAssertNil(TightMoment.update(later, pressure: 1, users: [], now: d + 4000))
    }

    func testGroups() {
        XCTAssertEqual(memoryGroup("/Library/Developer/CoreSimulator/Volumes/iOS/x/News.app/News", nil), simulatorGroup)
        XCTAssertEqual(memoryGroup("/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator", nil), simulatorGroup)
        XCTAssertEqual(memoryGroup("/bin/node", Proc(pid: 1, age: 1, command: "/bin/node /x/vite", path: "/bin/node")), "vite")
        // The number now belongs to another program.
        XCTAssertEqual(memoryGroup("/bin/node", Proc(pid: 1, age: 1, command: "/bin/old", path: "/bin/old")), "node")
    }

    func testAgentsInsideAnApp() {
        let procs = [Proc(pid: 1, parent: 0, age: 1, command: "", path: "/Applications/Term.app/Contents/MacOS/Term"), Proc(pid: 2, parent: 1, age: 1, command: "zsh", path: "/bin/zsh"),
                     Proc(pid: 3, parent: 2, age: 1, command: "claude", path: "/x/claude"), Proc(pid: 4, parent: 3, age: 1, command: "claude", path: "/x/claude"), Proc(pid: 5, parent: 9, age: 1, command: "codex", path: "/x/codex")]
        XCTAssertEqual(agentsInside("/Applications/Term.app", procs), 1)
        XCTAssertEqual(agentsInside("/Applications/Other.app", procs), 0)
    }

    func testDiskItemsAreKeptApart() {
        func f(_ a: Action) -> Finding { Finding(id: "x", title: "", detail: "", button: nil, action: a) }
        XCTAssertTrue(f(.trashWorktrees([])).isDisk); XCTAssertTrue(f(.openStorage).isDisk)
        XCTAssertFalse(f(.restartChrome).isDisk); XCTAssertFalse(f(.all([f(.openStorage), f(.restartChrome)])).isDisk)
    }
}
