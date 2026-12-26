import XCTest
@testable import MoppyCore

final class IdleWorkTests: XCTestCase {
    func proc(_ pid: Int32, parent: Int32 = 50, _ path: String, args: String = "") -> Proc {
        Proc(pid: pid, parent: parent, age: 90000, memory: 100 << 20, command: path + args, path: path)
    }

    func testIdleAgents() {
        var s = Snapshot()
        s.procs = [proc(1000, "claude"), proc(1001, parent: 1000, "/bin/sh"), proc(1002, "/x/bin/codex"), proc(1003, parent: 1, "/x/codex"),
                   proc(1004, "/x/bin/node", args: " /x/bin/gemini")]
        s.idle = [1000: 9000, 1001: 8000, 1002: 60, 1003: 9000, 1004: 7200]
        s.projects = [1000: "shop"]
        XCTAssertEqual(idleAgents(s).map(\.name), ["Claude Code", "Gemini CLI"], "one is working, one is detached")
        XCTAssertEqual(idleAgents(s).first?.idle, 8000)
        s.idle[1001] = 0
        XCTAssertEqual(idleAgents(s).map(\.name), ["Gemini CLI"], "a command it started is working")
        XCTAssertFalse(evaluate(s).contains { $0.automatic })
    }

    func testHelpersAreOfferedWhenIdleAndNoBuildRuns() {
        var s = Snapshot()
        s.procs = [proc(1, "/x/dotnet", args: " exec /x/VBCSCompiler.dll"), proc(2, "/x/watchman")]
        s.idle = [1: 7200, 2: 60]
        XCTAssertEqual(evaluate(s).map(\.action), [.stopHelpers([1])])
        s.procs.append(proc(3, "/bin/sh", args: " ./gradlew x"))
        XCTAssertTrue(evaluate(s).isEmpty)
    }

    func testTwoJavaVersionsAreReported() {
        let args = " -cp x org.gradle.launcher.daemon.bootstrap.GradleDaemon 9"
        var s = Snapshot()
        s.procs = [proc(1, "/j21/bin/java", args: args), proc(2, "/j21/bin/java", args: args)]
        XCTAssertTrue(evaluate(s).isEmpty)
        s.procs.append(proc(3, "/j26/bin/java", args: args))
        XCTAssertEqual(evaluate(s).map(\.id), ["many-Gradle"])
    }

    func testRepositoriesAreFoundAtAnyLevel() throws {
        let root = FileManager.default.temporaryDirectory.path + "/moppy-repos-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        for p in ["a/.git", "work/client/b/.git", "a/inner/.git", "node_modules/c/.git", ".hidden/d/.git", "Library/e/.git"] {
            try FileManager.default.createDirectory(atPath: "\(root)/\(p)", withIntermediateDirectories: true)
        }
        XCTAssertEqual(System.repositories(in: root), ["\(root)/a", "\(root)/work/client/b"])
    }

    func testTabs() {
        let now = Date(), old = now - 4 * 86400
        let a = Tab(id: "1", url: "https://a", title: "A", active: true), b = Tab(id: "2", url: "https://b", title: "B", active: false)
        let c = Tab(id: "3", url: "https://c", title: "C", active: false)
        let r = visit([a, b, c], seen: [a.key: old, b.key: old, "gone": old], now: now)
        XCTAssertEqual(r.stale, [b]); XCTAssertEqual(r.seen[a.key], now); XCTAssertEqual(r.seen[c.key], now)
        XCTAssertNil(r.seen["gone"]); XCTAssertFalse(b.key.contains("https"))
    }

    func testWorktreesWithUnsavedWorkAreKept() throws {
        // The real path, because git and the kernel both report it without symlinks.
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path.replacingOccurrences(of: "/var/", with: "/private/var/", options: .anchored)
        let root = base + "/moppy-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: root + "/shop", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: root) }
        let git = "git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false"
        System.run("/bin/sh", ["-c", """
        cd '\(root)/shop' && git init -q && \(git) commit -q --allow-empty -m a
        for n in clean dirty loose busy; do git worktree add -q -b $n ../wt-$n; done
        echo x > ../wt-dirty/new.txt
        cd ../wt-loose && git checkout -q --detach && \(git) commit -q --allow-empty -m only-here
        """])
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep"); sleeper.arguments = ["30"]
        sleeper.currentDirectoryURL = URL(fileURLWithPath: root + "/wt-busy")
        try sleeper.run()
        defer { sleeper.terminate() }

        XCTAssertEqual(System.worktrees(in: root, procs: System.processes()), WorktreeReport(), "all are recent")
        let r = System.worktrees(in: root, procs: System.processes(), age: 0)
        XCTAssertEqual(r.removable.map(\.name), ["shop/wt-clean"]); XCTAssertEqual(r.unsaved, 2)

        // Work that appears after the check is noticed before anything moves.
        try "x".write(toFile: root + "/wt-clean/late.txt", atomically: true, encoding: .utf8)
        XCTAssertTrue(System.trash(r.removable).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/wt-clean/late.txt"))

        // Undo brings back the folder, files git ignores, and git's own record.
        try FileManager.default.removeItem(atPath: root + "/wt-clean/late.txt")
        System.run("/bin/sh", ["-c", "echo .env >> '\(root)/shop/.git/info/exclude'; echo SECRET=1 > '\(root)/wt-clean/.env'"])
        let moved = System.trash(r.removable)
        XCTAssertEqual(moved.count, 1); XCTAssertFalse(FileManager.default.fileExists(atPath: root + "/wt-clean"))
        XCTAssertTrue(Undo.worktrees(moved).run())
        XCTAssertEqual(try String(contentsOfFile: root + "/wt-clean/.env", encoding: .utf8), "SECRET=1\n")
        let state = System.run("/bin/sh", ["-c", "cd '\(root)/wt-clean' && git status --porcelain --branch"])
        XCTAssertEqual(state, "## clean\n")
    }
}
