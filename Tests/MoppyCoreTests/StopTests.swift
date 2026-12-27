import XCTest
@testable import MoppyCore

final class StopTests: XCTestCase {
    func start(_ script: String, _ environment: [String: String] = [:], python: Bool = false) throws -> Process {
        let p = Process()
        // macOS hides the environment of its own programs, so those tests need one that isn't.
        let other = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"].first { FileManager.default.isExecutableFile(atPath: $0) }
        if python, other == nil { throw XCTSkip("needs Python from Homebrew") }
        p.executableURL = URL(fileURLWithPath: python ? other! : "/bin/bash"); p.arguments = ["-c", script]
        p.environment = ["PATH": "/usr/bin:/bin"].merging(environment) { $1 }
        try p.run()
        Thread.sleep(forTimeInterval: 0.3)
        return p
    }

    func testAProcessThatIgnoresTheRequestIsNotReportedAsStopped() throws {
        let p = try start("trap '' TERM; while :; do sleep 0.2; done")
        defer { kill(p.processIdentifier, SIGKILL) }
        XCTAssertEqual(Stopper.stop(first: [p.processIdentifier], force: false, patience: 0.6), .refused)
        XCTAssertTrue(p.isRunning)
        XCTAssertEqual(Stopper.stop(first: [p.processIdentifier], force: true, patience: 0.3), .stopped(1))
        // Process hears about the exit a moment after it happens.
        let limit = Date() + 5
        while p.isRunning, Date() < limit { Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertFalse(p.isRunning)
        XCTAssertEqual(Stopper.stop(first: [p.processIdentifier], force: true), .changed)
    }

    func testAReusedNumberIsADifferentProcess() throws {
        let p = try start("sleep 20"); defer { p.terminate() }
        var r = try XCTUnwrap(ProcRef(p.processIdentifier))
        XCTAssertTrue(r.isRunning)
        r.start -= 5
        XCTAssertFalse(r.isRunning)
    }

    func testUndoStartsItAgainWithTheSameSettings() throws {
        let file = FileManager.default.temporaryDirectory.path + "/moppy-undo-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: file) }
        let p = try start("import os,time\nopen('\(file)','a').write(os.environ['MODE']+'\\n')\nwhile True: time.sleep(0.1)", ["MODE": "a b=c", "CLAUDE_CODE_MESSAGING_TOKEN": "x"], python: true)
        Thread.sleep(forTimeInterval: 0.5)
        let launch = try XCTUnwrap(Launch(p.processIdentifier))
        XCTAssertNil(launch.environment["CLAUDE_CODE_MESSAGING_TOKEN"])
        XCTAssertEqual(Stopper.stop(first: [p.processIdentifier], force: true), .stopped(1))
        XCTAssertTrue(Undo.relaunch([launch]).run())
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "a b=c\na b=c\n")
        System.run("/usr/bin/pkill", ["-f", file])
    }

    func testOriginIsReadFromARealProcess() throws {
        let p = try start("import time\nwhile True: time.sleep(0.1)", ["CLAUDECODE": "1", "CLAUDE_CODE_SESSION_ID": "s1", "CLAUDE_PID": "7"], python: true); defer { p.terminate() }
        let o = Launch.read(p.processIdentifier).flatMap { origin(from: $0.environment) }
        XCTAssertEqual(o, Origin(agent: "Claude Code", session: "s1", agentPID: 7))
        XCTAssertNil(origin(from: ["CODEX_HOME": "/x"]), "a setting, not a mark")
    }

    func testUndoIsNotOfferedWhenSettingsAreHidden() throws {
        // macOS hides them only while System Integrity Protection is on. GitHub's Macs have it off.
        guard System.run("/usr/bin/csrutil", ["status"]).contains("status: enabled") else { throw XCTSkip("System Integrity Protection is off") }
        let p = try start("while :; do sleep 0.1; done", ["MODE": "x"]); defer { p.terminate() }
        XCTAssertNil(Launch(p.processIdentifier), "a restart would be missing MODE")
    }

    func testWorkIsGroupedBySession() {
        var s = Snapshot()
        func proc(_ pid: Int32, _ parent: Int32, _ path: String, _ mb: UInt64) -> Proc { Proc(pid: pid, parent: parent, age: 9, memory: mb << 20, command: path, path: path) }
        s.procs = [proc(10, 5, "claude", 100), proc(11, 10, "/x/mcp", 20), proc(12, 1, "/x/mcp", 30), proc(20, 1, "/x/api", 50)]
        s.projects = [10: "shop"]
        s.origins = [11: Origin(agent: "Claude Code", agentPID: 10), 12: Origin(agent: "Claude Code", session: "s", agentPID: 10), 20: Origin(agent: "Codex", session: "z", ended: true)]
        let w = agentWork(s)
        XCTAssertEqual(w.map(\.id), ["s", "z"], "live sessions first")
        XCTAssertEqual(w[0].memory, 150 << 20); XCTAssertEqual(w[0].project, "shop"); XCTAssertEqual(w[0].items, [.init(name: "mcp", count: 2, memory: 50 << 20)])
        XCTAssertTrue(w[1].ended)
    }

    func testSessionsEndAndResume() {
        func proc(_ pid: Int32, _ parent: Int32, _ path: String, _ args: String = "") -> Proc { Proc(pid: pid, parent: parent, age: 9000, command: path + args, path: path) }
        var t = OriginTracker()
        let marks: [Int32: Origin] = [5: Origin(agent: "Claude Code", session: "s1", agentPID: 100)]
        func update(_ p: [Proc]) -> [Int32: Origin] { t.update(p, start: { Double($0) }, read: { marks[$0] }) }
        let server = proc(5, 1, "/x/node"), other = proc(6, 200, "/x/node")
        XCTAssertEqual(update([proc(100, 50, "claude"), server])[5]?.ended, false)
        XCTAssertEqual(update([server])[5]?.ended, true)
        XCTAssertEqual(update([proc(101, 50, "claude", " --resume=s1"), server])[5]?.ended, false, "same session, new process")
        // No mark, but its parent was an agent when Moppy saw it.
        XCTAssertEqual(update([proc(200, 50, "/x/gemini"), other])[6]?.agent, "Gemini CLI")
        XCTAssertEqual(update([proc(6, 1, "/x/node")])[6], Origin(agent: "Gemini CLI", agentPID: 200, ended: true))
    }

    func testEndedSessionsAreReportedSooner() {
        var s = Snapshot()
        s.procs = [Proc(pid: 5, parent: 1, age: 2000, command: "/x/watcher", path: "/x/watcher")]
        s.idle = [5: 1900]
        XCTAssertTrue(evaluate(s).isEmpty)
        s.origins = [5: Origin(agent: "Codex", agentPID: 9, ended: true)]
        XCTAssertEqual(evaluate(s).map(\.id), ["left-watcher"]); XCTAssertTrue(evaluate(s)[0].detail.contains("Codex started it, and that session has ended."))
    }
}
