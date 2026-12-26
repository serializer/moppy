import XCTest
@testable import MoppyCore

final class FailureTests: XCTestCase {
    func testRepeatedCrashesInTheLastWeek() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"
        let now = Date()
        func report(_ name: String, daysAgo: Double) -> String { "\(name)-\(f.string(from: now - daysAgo * 86400)).ips" }
        let files = [1, 2, 3].map { report("My-App", daysAgo: $0) } + [1, 2, 9].map { report("Other", daysAgo: $0) } + ["Retired", "x.ips"]
        XCTAssertEqual(crashes(files, now: now), [Crash(name: "My-App", count: 3)])
    }

    func testLoginItemsWhoseProgramIsGone() throws {
        let dir = FileManager.default.temporaryDirectory.path + "/moppy-items-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let items: [String: NSDictionary] = [
            "gone": ["ProgramArguments": ["/nowhere/Helper", "-x"]], "fine": ["Program": "/bin/sh"], "empty": [:],
            "disk": ["Program": "/Volumes/Backup/tool"], "bare": ["ProgramArguments": ["tool"]]]
        for (name, d) in items { d.write(toFile: "\(dir)/\(name).plist", atomically: true) }
        XCTAssertEqual(System.brokenItems(in: dir).map(\.name), ["Helper"])
        XCTAssertNil(System.remove(BrokenItem(name: "Helper", file: "/etc/hosts")), "only items it finds can be removed")
    }

    func testAnyStuckHelperIsCaughtAndCanBeStoppedEveryTime() {
        var s = Snapshot()
        // A script waiting forever on its child, after the build that started them has gone.
        for i in Int32(0)..<3 {
            s.procs.append(Proc(pid: 10 + i, parent: 1, age: 90000, command: "/bin/sh /sdk/Uploader/run", path: "/bin/sh"))
            s.procs.append(Proc(pid: 20 + i, parent: 10 + i, age: 90000, command: "/sdk/Uploader/upload", path: "/sdk/Uploader/upload"))
        }
        s.idle = Dictionary(uniqueKeysWithValues: s.procs.map { ($0.pid, 3600) })
        XCTAssertEqual(evaluate(s).map(\.id), ["left-Uploader/run"])
        XCTAssertEqual(evaluate(s).first?.automatic, false)
        s.always = ["Uploader/run"]
        XCTAssertEqual(evaluate(s).first?.automatic, true)
    }

    func testLargeCachesAreWorthReviewing() {
        var s = Snapshot(); s.caches = [Cache(name: "npm", size: 11 << 30)]
        XCTAssertEqual(evaluate(s).map(\.action), [.openStorage])
        s.caches = [Cache(name: "npm", size: 1 << 30)]
        XCTAssertTrue(evaluate(s).isEmpty)
    }
}
