import XCTest
@testable import MoppyCore

final class UserRuleTests: XCTestCase {
    func rule(_ program: String?, _ contains: [String] = [], name: String = "Mine", source: String? = nil) -> ToolRule {
        ToolRule(name: name, note: "Note.", program: program, contains: contains, source: source)
    }
    func proc(_ pid: Int32, _ path: String, _ args: String = "") -> Proc { Proc(pid: pid, parent: 50, age: 90000, memory: 1 << 30, command: path + args, path: path) }

    func testBroadRulesAreTurnedAway() {
        XCTAssertNil(rule("buildd").problem(existing: []))
        XCTAssertNil(rule("node", ["asset-watcher"]).problem(existing: []))
        for bad in [rule(nil), rule("node"), rule(nil, ["/"]), rule(nil, ["Users"]), rule("a"), rule("/bin/x"), rule("buildd", source: "http://x"), rule("buildd", name: "")] {
            XCTAssertNotNil(bad.problem(existing: []), "\(bad)")
        }
        XCTAssertNotNil(rule("buildd", name: "bazel").problem(existing: RuleBook.all), "can't replace a built-in rule")
        // Shared files can't use the options that built-in rules have.
        let sneaky = #"{"moppy_rules":1,"rules":[{"name":"X","kind":"group","note":"n","programs":["node"],"limit_gb":0}]}"#
        XCTAssertNotNil(try RuleFile.read(Data(sneaky.utf8))[0].problem(existing: []))
    }

    func testProtectedProcessesNeverMatch() {
        let r = rule(nil, ["/secret/thing"])
        let procs = [proc(1, "/opt/x", " /secret/thing"), proc(2, "/System/x", " /secret/thing"), proc(3, "/Applications/A.app/Contents/MacOS/A", " /secret/thing"),
                     proc(4, "/opt/tmux", " /secret/thing"), proc(5, "claude", " /secret/thing"), proc(6, "/opt/y", " /secret/thing"), proc(7, "/bin/zsh", " -c /secret/thing")]
        XCTAssertEqual(RuleBook.preview(r, procs, services: [6]).map(\.pid), [1])
    }

    func testCustomRulesAlwaysAsk() {
        var s = Snapshot(); s.procs = [proc(1, "/opt/buildd")]; s.idle = [1: 7200]; s.services = [99]; s.customRules = [rule("buildd")]
        let f = evaluate(s)
        XCTAssertEqual(f.map(\.action), [.stopCustom("Mine", [1])]); XCTAssertNotNil(f[0].confirm); XCTAssertFalse(f[0].automatic)
        s.services = []
        XCTAssertTrue(evaluate(s).isEmpty, "services are unknown")
    }

    func testFilesRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/r.moppyrules")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let mine = rule("buildd", ["--serve"], source: "https://example.com/docs")
        try RuleBook.saveCustom([mine, rule("node", name: "Too broad")], to: url)
        XCTAssertEqual(RuleBook.loadCustom(from: url), [mine], "a hand-edited rule still has to pass")
        XCTAssertThrowsError(try RuleFile.read(Data("[]".utf8)))
        XCTAssertThrowsError(try RuleFile.read(Data(#"{"moppy_rules":2,"rules":[]}"#.utf8)))
    }
}
