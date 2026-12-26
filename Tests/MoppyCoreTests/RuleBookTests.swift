import XCTest
@testable import MoppyCore

final class RuleBookTests: XCTestCase {
    func proc(_ pid: Int32, _ path: String, _ args: String = "", gb: UInt64 = 0) -> Proc {
        Proc(pid: pid, parent: 50, age: 90000, memory: gb << 30, command: path + args, path: path)
    }

    func testTheFileIsValid() {
        XCTAssertGreaterThan(RuleBook.all.count, 12)
        XCTAssertEqual(Set(RuleBook.all.map(\.name)).count, RuleBook.all.count)
        for r in RuleBook.all {
            XCTAssertEqual(r.source?.scheme, "https", r.name)
            XCTAssertFalse(r.matches(proc(1, "/bin/anything")), "\(r.name) matches everything")
        }
    }

    func testRealCommandLines() {
        let cases: [(String, String, String)] = [
            ("/x/java", " -jar /b/install/ab12/A-server.jar --max_idle_secs=10800", "Bazel"),
            ("/x/dotnet", " /sdk/MSBuild.dll /nologo /nodemode:1 /nodeReuse:true", "MSBuild"),
            ("/x/dotnet", " exec /sdk/Roslyn/bincore/VBCSCompiler.dll -pipename:a", "The .NET compiler server"),
            ("/opt/homebrew/bin/watchman", " --foreground", "Watchman"),
            ("/x/bin/turbo", " --skip-infer daemon", "Turborepo"),
            ("/Applications/Ollama.app/Contents/Resources/ollama", " runner --model x", "Ollama model"),
            ("/x/python3", " -m ipykernel_launcher -f k.json", "Jupyter kernel")]
        for (path, args, name) in cases { XCTAssertEqual(proc(1, path, args).helper?.name, name) }
        XCTAssertNil(proc(1, "/Applications/Ollama.app/Contents/Resources/ollama", " serve").helper)
        XCTAssertNil(proc(1, "/bin/zsh", " -c 'tail VBCSCompiler.log'").helper, "only mentions it")
    }

    func testTooManyCopiesAreReportedWithASource() {
        var s = Snapshot()
        s.procs = (1...3).map { proc($0, "/x/java", " -jar /b/A-server.jar") }
        let f = evaluate(s)
        XCTAssertEqual(f.map(\.title), ["Bazel is running 3 servers"]); XCTAssertEqual(f[0].link?.url.host(), "bazel.build")
        s.procs = [proc(1, "/x/rust-analyzer", gb: 3), proc(2, "/x/gopls", gb: 2)]
        XCTAssertEqual(evaluate(s).map(\.title), ["2 language servers are using 5.0 GB"])
    }

    func testVersions() {
        XCTAssertTrue(isNewer("1.10.0", than: "1.9.9")); XCTAssertFalse(isNewer("1.9", than: "1.9.0"))
        XCTAssertFalse(isNewer("1.78.0", than: "1.78.0_1")); XCTAssertTrue(isNewer("2", than: "1.9"))
    }

    func testRememberedMatchesAgreeWithTheRulesAndAreFast() {
        var procs = System.processes()
        procs += [Proc(pid: 1, age: 1, command: "/x/java -jar A-SERVER.jar", path: "/x/java"), Proc(pid: 2, age: 1, command: "/bin/sh -c A-server.jar", path: "/bin/sh")]
        for p in procs { XCTAssertEqual(RuleBook.names(for: p), Set(RuleBook.all.filter { $0.matches(p) }.map(\.name))) }
        XCTAssertEqual(procs[procs.count - 2].helper?.name, "Bazel", "case doesn't matter"); XCTAssertNil(procs.last?.helper)
        var s = Snapshot(); s.procs = procs
        let start = Date(); _ = evaluate(s)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}
